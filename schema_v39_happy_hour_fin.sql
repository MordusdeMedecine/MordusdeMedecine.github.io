-- Happy hour : remise des cadeaux à la fin + courriel récapitulatif envoyé à la rédaction quand le happy hour se termine.
alter table public.happy_hour add column if not exists deliver text not null default 'end' check (deliver in ('now', 'end'));
alter table public.happy_hour add column if not exists recap_sent_at timestamptz;

-- Un nouveau créneau (dates modifiées) réarme le courriel récapitulatif.
create or replace function public.happy_hour_rearm()
returns trigger language plpgsql as $$
begin
  if new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at then new.recap_sent_at := null; end if;
  return new;
end $$;
drop trigger if exists happy_hour_rearm_trg on public.happy_hour;
create trigger happy_hour_rearm_trg before update on public.happy_hour for each row execute function public.happy_hour_rearm();

create or replace function public.happy_status()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare h public.happy_hour; n integer; free integer := null; cap integer;
begin
  select * into h from public.happy_hour where id = 1;
  if not found or not h.enabled or h.starts_at is null or h.ends_at is null or now() < h.starts_at or now() >= h.ends_at then
    return jsonb_build_object('open', false);
  end if;
  select count(*) into n from public.happy_leads where created_at >= h.starts_at;
  cap := greatest(0, h.max_claims - n);
  if h.offer_type = 'token' then
    select count(*) into free from public.privilege_tokens k join public.privilege_tickets t on t.id = k.ticket_id
      where k.ticket_id = h.ticket_id and t.active and k.used_at is null and k.failed < 5
        and not exists (select 1 from public.happy_leads l where l.token_id = k.id);
    cap := least(cap, coalesce(free, 0));
  end if;
  if cap <= 0 then return jsonb_build_object('open', false, 'full', true); end if;
  return jsonb_build_object('open', true, 'title', h.title, 'message', h.message, 'ends_at', h.ends_at, 'collect', h.collect,
    'offer_type', h.offer_type, 'offer_text', case when h.offer_type = 'token' then '' else h.offer_text end, 'left', cap,
    'actions', coalesce(h.actions, '[]'::jsonb), 'ambassador', coalesce(h.ambassador_opt, false), 'deliver', h.deliver, 'server_now', now());
end $$;

create or replace function public.happy_join(p_email text, p_whatsapp text, p_proofs jsonb default '{}'::jsonb, p_amb boolean default false)
returns jsonb language plpgsql security definer set search_path = public, storage as $$
declare h public.happy_hour; em text := lower(trim(coalesce(p_email, ''))); wa text := regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g');
        n integer; k public.privilege_tokens; a jsonb; kk text; v text; keep jsonb := '{}'::jsonb; pr jsonb := coalesce(p_proofs, '{}'::jsonb);
begin
  select * into h from public.happy_hour where id = 1 for update;
  if not found or not h.enabled or h.starts_at is null or h.ends_at is null or now() < h.starts_at or now() >= h.ends_at then
    return jsonb_build_object('ok', false, 'reason', 'closed'); end if;
  if jsonb_typeof(pr) <> 'object' then pr := '{}'::jsonb; end if;
  if em <> '' and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]{2,}$' then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if wa <> '' and (length(wa) < 8 or length(wa) > 15) then return jsonb_build_object('ok', false, 'reason', 'whatsapp'); end if;
  if length(em) > 200 then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if (h.collect = 'both' and (em = '' or wa = '')) or (h.collect = 'either' and em = '' and wa = '')
     or (h.collect = 'email' and em = '') or (h.collect = 'whatsapp' and wa = '') then
    return jsonb_build_object('ok', false, 'reason', 'missing'); end if;
  if h.collect = 'email' then wa := ''; elsif h.collect = 'whatsapp' then em := ''; end if;
  if exists (select 1 from public.happy_leads where (em <> '' and lower(email) = em) or (wa <> '' and whatsapp = wa)) then
    return jsonb_build_object('ok', false, 'reason', 'already'); end if;
  for a in select * from jsonb_array_elements(coalesce(h.actions, '[]'::jsonb)) loop
    kk := a->>'k'; v := pr->>kk;
    if coalesce((a->>'proof')::boolean, false) then
      if v is null or v !~ '^[0-9a-f-]{36}\.(jpg|png|webp)$' or not exists (select 1 from storage.objects o where o.bucket_id = 'happy-proofs' and o.name = v) then
        return jsonb_build_object('ok', false, 'reason', 'action', 'action', kk); end if;
      keep := keep || jsonb_build_object(kk, v);
    elsif kk = 'nl' then
      if em = '' or not exists (select 1 from public.newsletter_subscribers s where lower(s.email) = em) then
        return jsonb_build_object('ok', false, 'reason', 'action', 'action', kk); end if;
      keep := keep || jsonb_build_object(kk, 'ok');
    else
      if v is null or v <> 'ok' then return jsonb_build_object('ok', false, 'reason', 'action', 'action', kk); end if;
      keep := keep || jsonb_build_object(kk, 'ok');
    end if;
  end loop;
  select count(*) into n from public.happy_leads where created_at >= h.starts_at;
  if n >= h.max_claims then return jsonb_build_object('ok', false, 'reason', 'full'); end if;
  if h.offer_type = 'token' then
    select k2.* into k from public.privilege_tokens k2 join public.privilege_tickets t on t.id = k2.ticket_id
      where k2.ticket_id = h.ticket_id and t.active and k2.used_at is null and k2.failed < 5
        and not exists (select 1 from public.happy_leads x where x.token_id = k2.id)
      order by k2.created_at limit 1 for update of k2 skip locked;
    if not found then return jsonb_build_object('ok', false, 'reason', 'full'); end if;
    insert into public.happy_leads (email, whatsapp, token_id, proofs, ambassador) values (em, wa, k.id, keep, coalesce(p_amb, false) and h.ambassador_opt);
    if h.deliver = 'end' then return jsonb_build_object('ok', true, 'deferred', true, 'ends_at', h.ends_at); end if;
    return jsonb_build_object('ok', true, 'offer_type', 'token', 'slug', k.slug);
  end if;
  insert into public.happy_leads (email, whatsapp, proofs, ambassador) values (em, wa, keep, coalesce(p_amb, false) and h.ambassador_opt);
  if h.deliver = 'end' then return jsonb_build_object('ok', true, 'deferred', true, 'ends_at', h.ends_at); end if;
  return jsonb_build_object('ok', true, 'offer_type', h.offer_type, 'offer_text', h.offer_text);
end $$;
revoke all on function public.happy_join(text, text, jsonb, boolean) from public;
grant execute on function public.happy_join(text, text, jsonb, boolean) to anon, authenticated;

-- Appel de la fonction d'envoi (toutes les 5 minutes) seulement quand un happy hour est terminé et pas encore récapitulé.
create or replace function public.happy_recap_call()
returns void language plpgsql security definer set search_path = public, extensions as $$
declare u text; s text;
begin
  if not exists (select 1 from public.happy_hour where id = 1 and enabled and starts_at is not null and ends_at is not null and ends_at <= now() and recap_sent_at is null) then return; end if;
  select value into u from public.push_config where key = 'url';
  select value into s from public.push_config where key = 'secret';
  if u is null or s is null then return; end if;
  perform net.http_post(url := replace(u, 'push-send', 'happy-recap'), headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', s), body := '{}'::jsonb, timeout_milliseconds := 55000);
end $$;
revoke all on function public.happy_recap_call() from public;

select cron.unschedule('happy-recap') where exists (select 1 from cron.job where jobname = 'happy-recap');
select cron.schedule('happy-recap', '*/5 * * * *', 'select public.happy_recap_call()');
