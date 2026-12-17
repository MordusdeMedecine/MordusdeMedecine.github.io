-- Historique des happy hours : chaque session terminée est archivée (réglages + contacts).
create table if not exists public.happy_hour_history (
  id uuid primary key default gen_random_uuid(),
  title text not null default '',
  message text not null default '',
  starts_at timestamptz,
  ends_at timestamptz,
  collect text not null default 'both',
  offer_type text not null default 'token',
  offer_text text not null default '',
  ticket_label text not null default '',
  max_claims integer not null default 0,
  leads jsonb not null default '[]'::jsonb,
  leads_count integer not null default 0,
  archived_at timestamptz not null default now()
);
alter table public.happy_hour_history enable row level security;
drop policy if exists "happy_hour_history_admin_all" on public.happy_hour_history;
create policy "happy_hour_history_admin_all" on public.happy_hour_history for all using (public.is_admin()) with check (public.is_admin());

-- Archive la session en cours puis vide la liste des contacts (les jetons remis restent valables).
create or replace function public.happy_archive()
returns jsonb language plpgsql security definer set search_path = public as $$
declare h public.happy_hour; lj jsonb; n integer; lbl text := ''; hid uuid;
begin
  if not public.is_admin() then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into h from public.happy_hour where id = 1;
  if not found then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('email', l.email, 'whatsapp', l.whatsapp, 'slug', k.slug, 'at', l.created_at) order by l.created_at), '[]'::jsonb), count(*)
    into lj, n from public.happy_leads l left join public.privilege_tokens k on k.id = l.token_id;
  if n = 0 and (h.starts_at is null or h.ends_at is null) then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if h.ticket_id is not null then select coalesce(label, '') into lbl from public.privilege_tickets where id = h.ticket_id; end if;
  insert into public.happy_hour_history (title, message, starts_at, ends_at, collect, offer_type, offer_text, ticket_label, max_claims, leads, leads_count)
    values (h.title, h.message, h.starts_at, h.ends_at, h.collect, h.offer_type, h.offer_text, coalesce(lbl, ''), h.max_claims, lj, n) returning id into hid;
  delete from public.happy_leads where true;
  return jsonb_build_object('ok', true, 'id', hid, 'count', n);
end $$;
revoke all on function public.happy_archive() from public;
grant execute on function public.happy_archive() to authenticated;
