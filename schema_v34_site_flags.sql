-- Interrupteurs du site avec date d'expiration (ex. carte « Nouveauté » de l'accueil)
create table if not exists public.site_flags (
  key text primary key,
  visible boolean not null default true,
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.site_flags enable row level security;
drop policy if exists "site_flags_read" on public.site_flags;
create policy "site_flags_read" on public.site_flags for select using (true);
drop policy if exists "site_flags_admin_all" on public.site_flags;
create policy "site_flags_admin_all" on public.site_flags for all using (public.is_admin()) with check (public.is_admin());
-- Carte « Nouveauté : le calendrier » : visible 30 jours à partir de l'application de ce script
insert into public.site_flags (key, visible, expires_at) values ('new_cal', true, now() + interval '30 days')
on conflict (key) do nothing;
