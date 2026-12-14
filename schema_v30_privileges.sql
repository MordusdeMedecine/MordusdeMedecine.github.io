-- Privilèges : un groupe (nom + numéro offert) contenant plusieurs jetons. CHAQUE jeton a son propre lien (slug)
-- et ne sert qu'une fois : le lien d'un jeton utilisé devient une page 404, donc un lien ne se partage pas.
-- À lancer dans Supabase (SQL editor) UNE fois.
create table if not exists public.privilege_tickets (
  id uuid primary key default gen_random_uuid(),
  label text not null default '',
  issue_id integer not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.privilege_tokens (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.privilege_tickets(id) on delete cascade,
  slug text not null unique,
  token text not null unique,
  failed integer not null default 0,
  created_at timestamptz not null default now(),
  used_at timestamptz,
  used_by uuid
);
alter table public.privilege_tickets enable row level security;
alter table public.privilege_tokens enable row level security;
drop policy if exists "privilege_admin_all" on public.privilege_tickets;
create policy "privilege_admin_all" on public.privilege_tickets for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "privilege_tokens_admin_all" on public.privilege_tokens;
create policy "privilege_tokens_admin_all" on public.privilege_tokens for all using (public.is_admin()) with check (public.is_admin());

create or replace function public.privilege_add_rows(p_ticket uuid, p_count integer)
returns void language plpgsql security definer set search_path = public as $$
declare i integer;
begin
  for i in 1..p_count loop
    insert into public.privilege_tokens (ticket_id, slug, token) values (
      p_ticket,
      substr(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 1, 24),
      'MM-' || upper(substr(md5(gen_random_uuid()::text), 1, 4)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 4)));
  end loop;
end $$;
revoke all on function public.privilege_add_rows(uuid, integer) from public, anon, authenticated;

-- Création (admin) : un privilège avec n jetons (chacun son lien).
create or replace function public.privilege_create(p_label text, p_issue integer, p_count integer default 1)
returns uuid language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  if not exists (select 1 from public.issues where id = p_issue) then raise exception 'Numéro inconnu'; end if;
  if p_count < 1 or p_count > 100 then raise exception 'Entre 1 et 100 jetons'; end if;
  insert into public.privilege_tickets (label, issue_id) values (coalesce(trim(p_label), ''), p_issue) returning id into tid;
  perform public.privilege_add_rows(tid, p_count);
  return tid;
end $$;

create or replace function public.privilege_add_tokens(p_ticket uuid, p_count integer)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Accès refusé'; end if;
  if p_count < 1 or p_count > 100 then raise exception 'Entre 1 et 100 jetons'; end if;
  if not exists (select 1 from public.privilege_tickets where id = p_ticket) then raise exception 'Privilège inconnu'; end if;
  perform public.privilege_add_rows(p_ticket, p_count);
end $$;

-- Vérification publique : le lien est valable si son jeton n'est pas utilisé ni bloqué (sinon page 404).
create or replace function public.privilege_check(p_slug text)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_build_object('ok', true, 'label', t.label, 'issue_id', t.issue_id)
    from public.privilege_tokens k join public.privilege_tickets t on t.id = k.ticket_id
    where k.slug = p_slug and k.used_at is null and k.failed < 5 and t.active),
    jsonb_build_object('ok', false));
$$;

-- Utilisation (membre connecté) : le jeton doit correspondre au lien, une seule fois, 5 essais maximum.
create or replace function public.privilege_redeem(p_slug text, p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k public.privilege_tokens; t public.privilege_tickets;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'reason', 'login'); end if;
  select * into k from public.privilege_tokens where slug = p_slug for update;
  if not found or k.used_at is not null or k.failed >= 5 then return jsonb_build_object('ok', false, 'reason', 'gone'); end if;
  select * into t from public.privilege_tickets where id = k.ticket_id;
  if not t.active then return jsonb_build_object('ok', false, 'reason', 'gone'); end if;
  if upper(trim(coalesce(p_token, ''))) <> upper(k.token) then
    update public.privilege_tokens set failed = failed + 1 where id = k.id;
    return jsonb_build_object('ok', false, 'reason', case when k.failed + 1 >= 5 then 'gone' else 'bad' end, 'left', greatest(0, 4 - k.failed));
  end if;
  insert into public.unlocked_issues (user_id, issue_id) values (auth.uid(), t.issue_id) on conflict do nothing;
  update public.privilege_tokens set used_at = now(), used_by = auth.uid() where id = k.id;
  return jsonb_build_object('ok', true, 'issue_id', t.issue_id);
end $$;

revoke all on function public.privilege_create(text, integer, integer) from public, anon;
grant execute on function public.privilege_create(text, integer, integer) to authenticated;
revoke all on function public.privilege_add_tokens(uuid, integer) from public, anon;
grant execute on function public.privilege_add_tokens(uuid, integer) to authenticated;
revoke all on function public.privilege_redeem(text, text) from public, anon;
grant execute on function public.privilege_redeem(text, text) to authenticated;
grant execute on function public.privilege_check(text) to anon, authenticated;
