-- Happy hour : conditions (actions à faire avant de recevoir l'offre), captures d'écran comme preuve.
alter table public.happy_hour add column if not exists actions jsonb not null default '[]'::jsonb;
alter table public.happy_leads add column if not exists proofs jsonb not null default '{}'::jsonb;
alter table public.happy_hour add column if not exists ambassador_opt boolean not null default false;
alter table public.happy_leads add column if not exists ambassador boolean not null default false;

-- Bucket privé pour les captures (1 Mo max, JPEG/PNG/WebP).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('happy-proofs', 'happy-proofs', false, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set file_size_limit = 1048576, allowed_mime_types = array['image/jpeg','image/png','image/webp'], public = false;

create or replace function public.happy_is_open()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select enabled and now() >= starts_at and now() < ends_at from public.happy_hour where id = 1), false)
$$;
revoke all on function public.happy_is_open() from public;
grant execute on function public.happy_is_open() to anon, authenticated;

drop policy if exists "happy_proofs_insert" on storage.objects;
create policy "happy_proofs_insert" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'happy-proofs' and public.happy_is_open());
drop policy if exists "happy_proofs_admin_read" on storage.objects;
create policy "happy_proofs_admin_read" on storage.objects for select to authenticated
  using (bucket_id = 'happy-proofs' and public.is_admin());
drop policy if exists "happy_proofs_admin_delete" on storage.objects;
create policy "happy_proofs_admin_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'happy-proofs' and public.is_admin());

-- Statut public : ajoute la liste des actions demandées.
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
    'actions', coalesce(h.actions, '[]'::jsonb), 'ambassador', coalesce(h.ambassador_opt, false), 'server_now', now());
end $$;

-- Participation : vérifie les actions demandées (capture présente dans le bucket, abonnement newsletter, etc.).
drop function if exists public.happy_join(text, text);
drop function if exists public.happy_join(text, text, jsonb);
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
    return jsonb_build_object('ok', true, 'offer_type', 'token', 'slug', k.slug);
  end if;
  insert into public.happy_leads (email, whatsapp, proofs, ambassador) values (em, wa, keep, coalesce(p_amb, false) and h.ambassador_opt);
  return jsonb_build_object('ok', true, 'offer_type', h.offer_type, 'offer_text', h.offer_text);
end $$;
revoke all on function public.happy_join(text, text, jsonb, boolean) from public;
grant execute on function public.happy_join(text, text, jsonb, boolean) to anon, authenticated;

-- L'archive garde aussi les captures (chemins).
create or replace function public.happy_archive()
returns jsonb language plpgsql security definer set search_path = public as $$
declare h public.happy_hour; lj jsonb; n integer; lbl text := ''; hid uuid;
begin
  if not public.is_admin() then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into h from public.happy_hour where id = 1;
  if not found then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('email', l.email, 'whatsapp', l.whatsapp, 'slug', k.slug, 'at', l.created_at, 'proofs', l.proofs, 'amb', l.ambassador) order by l.created_at), '[]'::jsonb), count(*)
    into lj, n from public.happy_leads l left join public.privilege_tokens k on k.id = l.token_id;
  if n = 0 and (h.starts_at is null or h.ends_at is null) then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if h.ticket_id is not null then select coalesce(label, '') into lbl from public.privilege_tickets where id = h.ticket_id; end if;
  insert into public.happy_hour_history (title, message, starts_at, ends_at, collect, offer_type, offer_text, ticket_label, max_claims, leads, leads_count)
    values (h.title, h.message, h.starts_at, h.ends_at, h.collect, h.offer_type, h.offer_text, coalesce(lbl, ''), h.max_claims, lj, n) returning id into hid;
  delete from public.happy_leads where true;
  return jsonb_build_object('ok', true, 'id', hid, 'count', n);
end $$;
