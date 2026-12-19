-- v43 : bouton « Prévenir la Rédaction » sur le formulaire d'inscription / connexion.
-- Un visiteur (sans compte ou bloqué) laisse prénom, email, WhatsApp et sa difficulté.
-- La demande est gardée ici (lisible par l'admin seulement) et un courriel part à la Rédaction
-- via la fonction notify-aide (même secret que notify-report).

create table if not exists public.aide_inscription (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  email text not null check (char_length(email) between 3 and 160),
  whatsapp text not null default '' check (char_length(whatsapp) <= 20),
  prenom text not null default '' check (char_length(prenom) <= 40),
  difficulte text not null check (difficulte in ('pas_de_courriel', 'mot_de_passe', 'nom_utilisateur', 'autre')),
  details text not null default '' check (char_length(details) <= 500),
  compte text not null default '' check (compte in ('', 'aucun', 'non_confirme', 'confirme')),
  traite boolean not null default false
);
alter table public.aide_inscription enable row level security;
drop policy if exists "aide: admin lit" on public.aide_inscription;
create policy "aide: admin lit" on public.aide_inscription for select using (public.is_admin());
drop policy if exists "aide: admin modifie" on public.aide_inscription;
create policy "aide: admin modifie" on public.aide_inscription for update using (public.is_admin()) with check (public.is_admin());
drop policy if exists "aide: admin supprime" on public.aide_inscription;
create policy "aide: admin supprime" on public.aide_inscription for delete using (public.is_admin());
revoke all on public.aide_inscription from anon;
grant select, update, delete on public.aide_inscription to authenticated;

create or replace function public.aide_call(p_id bigint)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare u text; s text;
begin
  select value into u from public.push_config where key = 'url';
  select value into s from public.push_config where key = 'secret';
  if u is null or s is null then return; end if;
  perform net.http_post(url := replace(u, 'push-send', 'notify-aide'), headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', s), body := jsonb_build_object('aide_id', p_id), timeout_milliseconds := 30000);
exception when others then null;
end $$;
revoke all on function public.aide_call(bigint) from public;

-- Seule porte d'entrée pour les visiteurs. Limites : une demande par adresse toutes les 30 minutes,
-- 30 demandes par heure pour tout le site (évite qu'un robot remplisse la boîte de la Rédaction).
create or replace function public.demande_aide_inscription(p_email text, p_whatsapp text, p_prenom text, p_difficulte text, p_details text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  em text := lower(btrim(coalesce(p_email, '')));
  wa text := public.wa_clean(p_whatsapp);
  pr text := left(btrim(regexp_replace(coalesce(p_prenom, ''), '[<>]', '', 'g')), 40);
  dt text := left(btrim(coalesce(p_details, '')), 500);
  st text := 'aucun';
  rid bigint;
begin
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(em) > 160 then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if wa = 'INVALID' then return jsonb_build_object('ok', false, 'reason', 'whatsapp'); end if;
  if p_difficulte not in ('pas_de_courriel', 'mot_de_passe', 'nom_utilisateur', 'autre') then return jsonb_build_object('ok', false, 'reason', 'difficulte'); end if;
  if exists (select 1 from public.aide_inscription where email = em and created_at > now() - interval '30 minutes') then
    return jsonb_build_object('ok', true, 'already', true); end if;
  if (select count(*) from public.aide_inscription where created_at > now() - interval '1 hour') >= 30 then
    return jsonb_build_object('ok', false, 'reason', 'limit'); end if;
  select case when u.email_confirmed_at is null then 'non_confirme' else 'confirme' end into st
    from auth.users u where lower(u.email) = em limit 1;
  insert into public.aide_inscription (email, whatsapp, prenom, difficulte, details, compte)
    values (em, coalesce(wa, ''), pr, p_difficulte, dt, coalesce(st, 'aucun')) returning id into rid;
  perform public.aide_call(rid);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.demande_aide_inscription(text, text, text, text, text) from public;
grant execute on function public.demande_aide_inscription(text, text, text, text, text) to anon, authenticated;
