-- Tournoi : validation des inscriptions par l'admin (nom Facebook à comparer avec la liste d'abonnés)
alter table public.tournoi_inscriptions
  add column if not exists fb_name text,
  add column if not exists validated boolean not null default false,
  add column if not exists validated_at timestamptz;

-- le compteur public ne compte que les inscriptions validées
create or replace function public.tournoi_count() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from tournoi_inscriptions where validated
$$;

-- état de l'utilisateur connecté : none | pending | validated
drop function if exists public.tournoi_status();
create function public.tournoi_status() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select case when validated then 'validated' else 'pending' end
                   from tournoi_inscriptions where user_id = auth.uid()), 'none')
$$;

-- inscription : nom Facebook obligatoire + étape 3 déclarée ; l'inscription reste « en attente » jusqu'à validation admin
drop function if exists public.tournoi_register(boolean, boolean);
create function public.tournoi_register(p_fb_name text, p_inv boolean) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n text := btrim(coalesce(p_fb_name,''));
begin
  if uid is null then raise exception 'Connecte-toi pour t''inscrire.'; end if;
  if exists (select 1 from profiles where id = uid and (coalesce(suspended,false) or closed_at is not null)) then
    raise exception 'Ton compte ne peut pas s''inscrire pour le moment.';
  end if;
  if char_length(n) < 2 or char_length(n) > 80 then raise exception 'Écris ton nom tel qu''il apparaît sur Facebook.'; end if;
  if not coalesce(p_inv,false) then raise exception 'Termine les 3 étapes avant de confirmer.'; end if;
  insert into tournoi_inscriptions (user_id, fb_ack, invited, fb_name) values (uid, true, true, n)
    on conflict (user_id) do update set fb_name = excluded.fb_name where not tournoi_inscriptions.validated;
  return (select case when validated then 'validated' else 'pending' end from tournoi_inscriptions where user_id = uid);
end $$;

-- admin : liste
create or replace function public.tournoi_admin_list()
returns table(user_id uuid, nom text, fb_name text, validated boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  return query select t.user_id, coalesce(nullif(p.first_name,''), nullif(p.username,''), 'Membre'), t.fb_name, t.validated, t.created_at
    from tournoi_inscriptions t left join profiles p on p.id = t.user_id order by t.validated, t.created_at;
end $$;

-- admin : valider / remettre en attente / retirer
create or replace function public.tournoi_admin_set(p_user uuid, p_action text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  if p_action = 'validate' then update tournoi_inscriptions set validated = true, validated_at = now() where user_id = p_user;
  elsif p_action = 'pending' then update tournoi_inscriptions set validated = false, validated_at = null where user_id = p_user;
  elsif p_action = 'remove' then delete from tournoi_inscriptions where user_id = p_user;
  else raise exception 'Action inconnue.'; end if;
end $$;

revoke all on function public.tournoi_status(), public.tournoi_register(text,boolean), public.tournoi_admin_list(), public.tournoi_admin_set(uuid,text) from public, anon, authenticated;
grant execute on function public.tournoi_status(), public.tournoi_register(text,boolean) to authenticated;
grant execute on function public.tournoi_admin_list(), public.tournoi_admin_set(uuid,text) to authenticated;
grant execute on function public.tournoi_count() to anon, authenticated;
