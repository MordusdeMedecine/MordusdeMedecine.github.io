-- Happy hour : offre limitée dans le temps (démarre et s'arrête seule, d'après l'heure du serveur).
-- Modalité 1 : la personne laisse son email et/ou son numéro WhatsApp, et reçoit l'offre définie par l'admin.
create table if not exists public.happy_hour (
  id integer primary key default 1 check (id = 1),
  enabled boolean not null default false,
  title text not null default '',
  message text not null default '',
  starts_at timestamptz,
  ends_at timestamptz,
  collect text not null default 'both' check (collect in ('both', 'either', 'email', 'whatsapp')),
  offer_type text not null default 'token' check (offer_type in ('token', 'price', 'text')),
  offer_text text not null default '',
  ticket_id uuid references public.privilege_tickets(id) on delete set null,
  max_claims integer not null default 30 check (max_claims between 1 and 1000),
  updated_at timestamptz not null default now()
);
create table if not exists public.happy_leads (
  id uuid primary key default gen_random_uuid(),
  email text not null default '',
  whatsapp text not null default '',
  token_id uuid references public.privilege_tokens(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists happy_leads_email_uq on public.happy_leads (lower(email)) where email <> '';
create unique index if not exists happy_leads_wa_uq on public.happy_leads (whatsapp) where whatsapp <> '';
alter table public.happy_hour enable row level security;
alter table public.happy_leads enable row level security;
drop policy if exists "happy_hour_admin_all" on public.happy_hour;
create policy "happy_hour_admin_all" on public.happy_hour for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "happy_leads_admin_all" on public.happy_leads;
create policy "happy_leads_admin_all" on public.happy_leads for all using (public.is_admin()) with check (public.is_admin());

-- État public : ouvert seulement entre le début et la fin, et tant qu'il reste de quoi servir.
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
    'server_now', now());
end $$;

-- Participation : valide les coordonnées, une seule participation par email / numéro, remet l'offre.
create or replace function public.happy_join(p_email text, p_whatsapp text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare h public.happy_hour; em text := lower(trim(coalesce(p_email, ''))); wa text := regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g');
        n integer; k public.privilege_tokens; l uuid;
begin
  select * into h from public.happy_hour where id = 1 for update;
  if not found or not h.enabled or h.starts_at is null or h.ends_at is null or now() < h.starts_at or now() >= h.ends_at then
    return jsonb_build_object('ok', false, 'reason', 'closed'); end if;
  if em <> '' and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]{2,}$' then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if wa <> '' and (length(wa) < 8 or length(wa) > 15) then return jsonb_build_object('ok', false, 'reason', 'whatsapp'); end if;
  if length(em) > 200 then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if (h.collect = 'both' and (em = '' or wa = '')) or (h.collect = 'either' and em = '' and wa = '')
     or (h.collect = 'email' and em = '') or (h.collect = 'whatsapp' and wa = '') then
    return jsonb_build_object('ok', false, 'reason', 'missing'); end if;
  if h.collect = 'email' then wa := ''; elsif h.collect = 'whatsapp' then em := ''; end if;
  if exists (select 1 from public.happy_leads where (em <> '' and lower(email) = em) or (wa <> '' and whatsapp = wa)) then
    return jsonb_build_object('ok', false, 'reason', 'already'); end if;
  select count(*) into n from public.happy_leads where created_at >= h.starts_at;
  if n >= h.max_claims then return jsonb_build_object('ok', false, 'reason', 'full'); end if;
  if h.offer_type = 'token' then
    select k2.* into k from public.privilege_tokens k2 join public.privilege_tickets t on t.id = k2.ticket_id
      where k2.ticket_id = h.ticket_id and t.active and k2.used_at is null and k2.failed < 5
        and not exists (select 1 from public.happy_leads x where x.token_id = k2.id)
      order by k2.created_at limit 1 for update of k2 skip locked;
    if not found then return jsonb_build_object('ok', false, 'reason', 'full'); end if;
    insert into public.happy_leads (email, whatsapp, token_id) values (em, wa, k.id);
    return jsonb_build_object('ok', true, 'offer_type', 'token', 'slug', k.slug);
  end if;
  insert into public.happy_leads (email, whatsapp) values (em, wa);
  return jsonb_build_object('ok', true, 'offer_type', h.offer_type, 'offer_text', h.offer_text);
end $$;
revoke all on function public.happy_status() from public;
revoke all on function public.happy_join(text, text) from public;
grant execute on function public.happy_status() to anon, authenticated;
grant execute on function public.happy_join(text, text) to anon, authenticated;
