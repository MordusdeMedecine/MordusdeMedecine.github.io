-- v44 : Jeux de société (bêta) · tic-tac-toe contre un vrai joueur, dans le Dortoir
-- À lancer dans Supabase > SQL Editor. Sans danger si relancé.
-- Les joueurs ne modifient jamais la table directement : tout passe par les fonctions ttt_* (contrôle du tour, de la case, de la victoire).

create table if not exists public.ttt_games (
  id          uuid primary key default gen_random_uuid(),
  host        uuid not null references auth.users(id) on delete cascade,
  host_name   text not null default '',
  guest       uuid references auth.users(id) on delete set null,
  guest_name  text not null default '',
  sym_set     text not null default 'A' check (sym_set in ('trad','A','B','C')),
  host_sym    smallint not null default 0 check (host_sym in (0,1)),
  -- 9 caractères : '-' vide, '0' = case de l'hôte, '1' = case de l'invité
  board       text not null default '---------' check (char_length(board) = 9),
  starter     smallint not null default 0 check (starter in (0,1)),
  turn        smallint not null default 0 check (turn in (0,1)),
  status      text not null default 'waiting' check (status in ('waiting','playing','won','draw','left')),
  winner      smallint check (winner in (0,1)),
  wins_host   int not null default 0,
  wins_guest  int not null default 0,
  draws       int not null default 0,
  round       int not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists ttt_games_status_idx on public.ttt_games (status, created_at desc);

alter table public.ttt_games enable row level security;
drop policy if exists "ttt: lecture" on public.ttt_games;
create policy "ttt: lecture" on public.ttt_games for select to authenticated
  using (status = 'waiting' or host = auth.uid() or guest = auth.uid() or public.is_admin());
revoke all on public.ttt_games from anon, authenticated;
grant select on public.ttt_games to authenticated;

-- ---------- utilitaires ----------
create or replace function public.ttt_winner(b text) returns int
language plpgsql immutable as $$
declare
  lines int[] := array[1,2,3, 4,5,6, 7,8,9, 1,4,7, 2,5,8, 3,6,9, 1,5,9, 3,5,7];
  i int; a text;
begin
  for i in 0..7 loop
    a := substr(b, lines[i*3+1], 1);
    if a <> '-' and a = substr(b, lines[i*3+2], 1) and a = substr(b, lines[i*3+3], 1) then
      return a::int;
    end if;
  end loop;
  return null;
end $$;

create or replace function public.ttt_check_member() returns uuid
language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Connecte-toi pour jouer.'; end if;
  if exists (select 1 from profiles where id = uid and (coalesce(suspended,false) or closed_at is not null)) then
    raise exception 'Ton compte ne peut pas jouer pour le moment.';
  end if;
  return uid;
end $$;

create or replace function public.ttt_name() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(first_name,''), nullif(username,''), 'Un mordu') from profiles where id = auth.uid()
$$;

-- ---------- créer une partie (en attente d'un adversaire) ----------
create or replace function public.ttt_create(p_set text default 'A', p_host_sym int default 0)
returns public.ttt_games language plpgsql security definer set search_path = public as $$
declare uid uuid := ttt_check_member(); g ttt_games;
begin
  delete from ttt_games where updated_at < now() - interval '2 days';
  update ttt_games set status = 'left', updated_at = now() where host = uid and status = 'waiting';
  if p_set not in ('trad','A','B','C') then p_set := 'A'; end if;
  insert into ttt_games (host, host_name, sym_set, host_sym)
  values (uid, ttt_name(), p_set, case when p_host_sym = 1 then 1 else 0 end)
  returning * into g;
  return g;
end $$;

-- ---------- rejoindre ----------
create or replace function public.ttt_join(p_id uuid)
returns public.ttt_games language plpgsql security definer set search_path = public as $$
declare uid uuid := ttt_check_member(); g ttt_games;
begin
  select * into g from ttt_games where id = p_id for update;
  if not found then raise exception 'Cette partie n''existe plus.'; end if;
  if g.host = uid then raise exception 'C''est ta propre partie : invite un ami avec le lien.'; end if;
  if g.status <> 'waiting' then
    if g.guest = uid then return g; end if;
    raise exception 'Cette partie a déjà commencé ou est terminée.';
  end if;
  update ttt_games set guest = uid, guest_name = ttt_name(), status = 'playing', turn = starter, updated_at = now()
  where id = p_id returning * into g;
  return g;
end $$;

-- ---------- jouer un coup (cases 0 à 8) ----------
create or replace function public.ttt_move(p_id uuid, p_cell int)
returns public.ttt_games language plpgsql security definer set search_path = public as $$
declare uid uuid := ttt_check_member(); g ttt_games; me int; w int; nb text;
begin
  select * into g from ttt_games where id = p_id for update;
  if not found then raise exception 'Cette partie n''existe plus.'; end if;
  me := case when g.host = uid then 0 when g.guest = uid then 1 else null end;
  if me is null then raise exception 'Tu ne joues pas dans cette partie.'; end if;
  if g.status <> 'playing' then raise exception 'La partie n''est pas en cours.'; end if;
  if g.turn <> me then raise exception 'Ce n''est pas ton tour.'; end if;
  if p_cell is null or p_cell < 0 or p_cell > 8 then raise exception 'Case invalide.'; end if;
  if substr(g.board, p_cell + 1, 1) <> '-' then raise exception 'Cette case est déjà prise.'; end if;
  nb := overlay(g.board placing me::text from p_cell + 1 for 1);
  w := ttt_winner(nb);
  if w is not null then
    update ttt_games set board = nb, status = 'won', winner = w,
      wins_host = wins_host + case when w = 0 then 1 else 0 end,
      wins_guest = wins_guest + case when w = 1 then 1 else 0 end, updated_at = now()
    where id = p_id returning * into g;
  elsif position('-' in nb) = 0 then
    update ttt_games set board = nb, status = 'draw', draws = draws + 1, updated_at = now()
    where id = p_id returning * into g;
  else
    update ttt_games set board = nb, turn = 1 - me, updated_at = now()
    where id = p_id returning * into g;
  end if;
  return g;
end $$;

-- ---------- rejouer (l'autre joueur commence) ----------
create or replace function public.ttt_rematch(p_id uuid)
returns public.ttt_games language plpgsql security definer set search_path = public as $$
declare uid uuid := ttt_check_member(); g ttt_games;
begin
  select * into g from ttt_games where id = p_id for update;
  if not found then raise exception 'Cette partie n''existe plus.'; end if;
  if uid not in (g.host, coalesce(g.guest, g.host)) then raise exception 'Tu ne joues pas dans cette partie.'; end if;
  if g.status in ('won','draw') then
    update ttt_games set board = '---------', status = 'playing', winner = null,
      starter = 1 - starter, turn = 1 - starter, round = round + 1, updated_at = now()
    where id = p_id returning * into g;
  end if;
  return g;
end $$;

-- ---------- quitter ----------
create or replace function public.ttt_leave(p_id uuid)
returns public.ttt_games language plpgsql security definer set search_path = public as $$
declare uid uuid := ttt_check_member(); g ttt_games;
begin
  select * into g from ttt_games where id = p_id for update;
  if not found then raise exception 'Cette partie n''existe plus.'; end if;
  if uid not in (g.host, coalesce(g.guest, g.host)) then raise exception 'Tu ne joues pas dans cette partie.'; end if;
  if g.status in ('waiting','playing') then
    update ttt_games set status = 'left', updated_at = now() where id = p_id returning * into g;
  end if;
  return g;
end $$;

revoke all on function public.ttt_winner(text), public.ttt_check_member(), public.ttt_name(),
  public.ttt_create(text,int), public.ttt_join(uuid), public.ttt_move(uuid,int),
  public.ttt_rematch(uuid), public.ttt_leave(uuid) from public, anon, authenticated;
grant execute on function public.ttt_create(text,int), public.ttt_join(uuid), public.ttt_move(uuid,int),
  public.ttt_rematch(uuid), public.ttt_leave(uuid) to authenticated;
