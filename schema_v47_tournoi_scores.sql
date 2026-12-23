-- Tournoi du tir à la seringue : scores (capture d'écran + score), validation admin, vitrine publique
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tournoi-proofs','tournoi-proofs',false,1048576,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create table if not exists public.tournoi_scores (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  score       int  not null check (score between 0 and 100000),
  proof_path  text not null,
  status      text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  reviewed_at timestamptz
);
alter table public.tournoi_scores enable row level security;
drop policy if exists "tournoi scores: lecture" on public.tournoi_scores;
create policy "tournoi scores: lecture" on public.tournoi_scores for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
revoke all on public.tournoi_scores from anon, authenticated;
grant select on public.tournoi_scores to authenticated;

create table if not exists public.tournoi_settings (id int primary key default 1 check (id = 1), closed boolean not null default false, closes_at timestamptz);
insert into public.tournoi_settings (id, closed) values (1, false) on conflict (id) do nothing;
alter table public.tournoi_settings enable row level security;
revoke all on public.tournoi_settings from anon, authenticated;

-- le tournoi est clos : clôture manuelle OU date limite dépassée
create or replace function public.tournoi_closed() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select closed or (closes_at is not null and now() >= closes_at) from tournoi_settings where id = 1), false)
$$;

create or replace function public.tournoi_deadline() returns timestamptz
language sql stable security definer set search_path = public as $$
  select closes_at from tournoi_settings where id = 1
$$;

create or replace function public.tournoi_admin_deadline(p_at timestamptz) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  update tournoi_settings set closes_at = p_at where id = 1;
end $$;

create or replace function public.tournoi_admin_close(p_closed boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  update tournoi_settings set closed = coalesce(p_closed,false) where id = 1;
end $$;

drop policy if exists "tournoi_proofs_insert" on storage.objects;
create policy "tournoi_proofs_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'tournoi-proofs' and (storage.foldername(name))[1] = auth.uid()::text and not public.tournoi_closed());
drop policy if exists "tournoi_proofs_admin_read" on storage.objects;
create policy "tournoi_proofs_admin_read" on storage.objects for select to authenticated
  using (bucket_id = 'tournoi-proofs' and public.is_admin());
drop policy if exists "tournoi_proofs_admin_delete" on storage.objects;
create policy "tournoi_proofs_admin_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'tournoi-proofs' and public.is_admin());

-- envoi d'un score (inscrit validé seulement)
create or replace function public.tournoi_submit_score(p_score int, p_path text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur tournoi_scores;
begin
  if uid is null then raise exception 'Connecte-toi pour envoyer ton score.'; end if;
  if tournoi_closed() then raise exception 'Le tournoi est terminé : les scores ne peuvent plus être envoyés ni modifiés.'; end if;
  if not exists (select 1 from tournoi_inscriptions where user_id = uid and validated) then
    raise exception 'Seuls les inscrits validés peuvent envoyer un score.';
  end if;
  if p_score is null or p_score < 0 or p_score > 100000 then raise exception 'Score invalide.'; end if;
  if p_path is null or split_part(p_path,'/',1) <> uid::text or char_length(p_path) > 200 then raise exception 'Capture invalide.'; end if;
  select * into cur from tournoi_scores where user_id = uid;
  if found and cur.status = 'approved' and p_score <= cur.score then
    raise exception 'Ton score validé (%) est déjà égal ou supérieur.', cur.score;
  end if;
  insert into tournoi_scores (user_id, score, proof_path) values (uid, p_score, p_path)
  on conflict (user_id) do update set score = excluded.score, proof_path = excluded.proof_path,
    status = 'pending', updated_at = now(), reviewed_at = null;
  return 'pending';
end $$;

-- mon score : score, statut
create or replace function public.tournoi_my_score() returns table(score int, status text)
language sql stable security definer set search_path = public as $$
  select s.score, s.status from tournoi_scores s where s.user_id = auth.uid()
$$;

-- vitrine publique : prénom + score, scores validés seulement ; 3 premiers pendant le tournoi, classement complet après la clôture
create or replace function public.tournoi_vitrine() returns table(nom text, score int)
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(p.first_name,''), nullif(p.username,''), 'Membre'), s.score
  from tournoi_scores s left join profiles p on p.id = s.user_id
  where s.status = 'approved'
  order by s.score desc, s.updated_at asc
  limit (case when tournoi_closed() then 30 else 3 end)
$$;

-- admin
create or replace function public.tournoi_admin_scores()
returns table(user_id uuid, nom text, fb_name text, score int, proof_path text, status text, updated_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  return query select s.user_id, coalesce(nullif(p.first_name,''), nullif(p.username,''), 'Membre'), i.fb_name, s.score, s.proof_path, s.status, s.updated_at
    from tournoi_scores s left join profiles p on p.id = s.user_id left join tournoi_inscriptions i on i.user_id = s.user_id
    order by (s.status = 'pending') desc, s.score desc;
end $$;

create or replace function public.tournoi_admin_score_set(p_user uuid, p_action text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  if p_action = 'approve' then update tournoi_scores set status = 'approved', reviewed_at = now() where user_id = p_user;
  elsif p_action = 'reject' then update tournoi_scores set status = 'rejected', reviewed_at = now() where user_id = p_user;
  elsif p_action = 'remove' then delete from tournoi_scores where user_id = p_user;
  else raise exception 'Action inconnue.'; end if;
end $$;

revoke all on function public.tournoi_submit_score(int,text), public.tournoi_my_score(), public.tournoi_vitrine(),
  public.tournoi_admin_scores(), public.tournoi_admin_score_set(uuid,text), public.tournoi_closed(), public.tournoi_deadline(), public.tournoi_admin_close(boolean), public.tournoi_admin_deadline(timestamptz) from public, anon, authenticated;
grant execute on function public.tournoi_submit_score(int,text), public.tournoi_my_score() to authenticated;
grant execute on function public.tournoi_vitrine(), public.tournoi_closed(), public.tournoi_deadline() to anon, authenticated;
grant execute on function public.tournoi_admin_close(boolean), public.tournoi_admin_deadline(timestamptz) to authenticated;
grant execute on function public.tournoi_admin_scores(), public.tournoi_admin_score_set(uuid,text) to authenticated;


-- plus aucune nouvelle inscription ni modification d'inscription une fois le tournoi clos
create or replace function public.tournoi_register(p_fb_name text, p_inv boolean) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n text := btrim(coalesce(p_fb_name,''));
begin
  if uid is null then raise exception 'Connecte-toi pour t''inscrire.'; end if;
  if tournoi_closed() then raise exception 'Le tournoi est terminé : les inscriptions sont fermées.'; end if;
  if exists (select 1 from profiles where id = uid and (coalesce(suspended,false) or closed_at is not null)) then
    raise exception 'Ton compte ne peut pas s''inscrire pour le moment.';
  end if;
  if char_length(n) < 2 or char_length(n) > 80 then raise exception 'Écris ton nom tel qu''il apparaît sur Facebook.'; end if;
  if not coalesce(p_inv,false) then raise exception 'Termine les 3 étapes avant de confirmer.'; end if;
  insert into tournoi_inscriptions (user_id, fb_ack, invited, fb_name) values (uid, true, true, n)
    on conflict (user_id) do update set fb_name = excluded.fb_name where not tournoi_inscriptions.validated;
  return (select case when validated then 'validated' else 'pending' end from tournoi_inscriptions where user_id = uid);
end $$;
revoke all on function public.tournoi_register(text,boolean) from public, anon, authenticated;
grant execute on function public.tournoi_register(text,boolean) to authenticated;
