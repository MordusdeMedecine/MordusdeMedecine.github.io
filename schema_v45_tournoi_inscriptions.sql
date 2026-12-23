-- Tournoi du tir à la seringue : inscriptions (10 inscrits pour démarrer)
create table if not exists public.tournoi_inscriptions (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  fb_ack     boolean not null default false,
  invited    boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.tournoi_inscriptions enable row level security;
drop policy if exists "tournoi: sa ligne" on public.tournoi_inscriptions;
create policy "tournoi: sa ligne" on public.tournoi_inscriptions for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
revoke all on public.tournoi_inscriptions from anon, authenticated;
grant select on public.tournoi_inscriptions to authenticated;

-- compteur public (nombre seulement)
create or replace function public.tournoi_count() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from tournoi_inscriptions
$$;

-- état de l'utilisateur connecté
create or replace function public.tournoi_status() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tournoi_inscriptions where user_id = auth.uid())
$$;

-- inscription : compte actif + étapes 1 et 3 déclarées (déclaratif, Facebook ne permet pas de vérifier)
create or replace function public.tournoi_register(p_fb boolean, p_inv boolean) returns int
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Connecte-toi pour t''inscrire.'; end if;
  if exists (select 1 from profiles where id = uid and (coalesce(suspended,false) or closed_at is not null)) then
    raise exception 'Ton compte ne peut pas s''inscrire pour le moment.';
  end if;
  if not (coalesce(p_fb,false) and coalesce(p_inv,false)) then raise exception 'Termine les 3 étapes avant de confirmer.'; end if;
  insert into tournoi_inscriptions (user_id, fb_ack, invited) values (uid, true, true) on conflict (user_id) do nothing;
  return (select count(*)::int from tournoi_inscriptions);
end $$;

revoke all on function public.tournoi_count(), public.tournoi_status(), public.tournoi_register(boolean,boolean) from public, anon, authenticated;
grant execute on function public.tournoi_count() to anon, authenticated;
grant execute on function public.tournoi_status(), public.tournoi_register(boolean,boolean) to authenticated;
