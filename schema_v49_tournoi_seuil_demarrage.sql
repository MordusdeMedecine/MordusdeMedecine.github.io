-- v49 : l'envoi des captures s'ouvre seulement quand le tournoi a démarré (10 inscrits validés).
-- Une fois le seuil atteint, l'état « démarré » est mémorisé (un retrait ensuite ne referme pas l'envoi).
alter table public.tournoi_settings add column if not exists min_inscrits int not null default 10;
alter table public.tournoi_settings add column if not exists started boolean not null default false;

create or replace function public.tournoi_started() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select s.started or (select count(*) from tournoi_inscriptions where validated) >= s.min_inscrits
                   from tournoi_settings s where s.id = 1), false)
$$;
revoke all on function public.tournoi_started() from public;
grant execute on function public.tournoi_started() to anon, authenticated;

create or replace function public.tournoi_latch_started() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update tournoi_settings s set started = true
   where s.id = 1 and not s.started
     and (select count(*) from tournoi_inscriptions where validated) >= s.min_inscrits;
  return null;
end $$;
revoke all on function public.tournoi_latch_started() from public, anon, authenticated;
drop trigger if exists trg_tournoi_latch on public.tournoi_inscriptions;
create trigger trg_tournoi_latch after insert or update of validated on public.tournoi_inscriptions
  for each statement execute function public.tournoi_latch_started();

create or replace function public.tournoi_submit_score(p_score integer, p_path text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur tournoi_scores;
begin
  if uid is null then raise exception 'Connecte-toi pour envoyer ton score.'; end if;
  if tournoi_closed() then raise exception 'Le tournoi est terminé : les scores ne peuvent plus être envoyés ni modifiés.'; end if;
  if not tournoi_started() then raise exception 'Le tournoi n''a pas encore démarré : l''envoi des captures s''ouvre dès 10 inscrits validés.'; end if;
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

drop policy if exists tournoi_proofs_insert on storage.objects;
create policy tournoi_proofs_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'tournoi-proofs' and (storage.foldername(name))[1] = auth.uid()::text
              and not public.tournoi_closed() and public.tournoi_started());
