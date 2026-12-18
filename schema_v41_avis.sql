-- Formulaire d'avis « Mon cahier de garde » (page /avis/, partagée sur WhatsApp).
-- Tout le monde peut envoyer une réponse (sans compte). Seul l'admin peut les lire,
-- y compris le contact (WhatsApp ou email) laissé de façon facultative.

create table if not exists public.avis_reponses (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  enquete text not null default 'cahier-2026-12' check (char_length(enquete) <= 40),
  situation text not null check (situation in (
    'pas_compris', 'pas_regarde', 'pas_mon_truc', 'aime_sans_compte', 'compte_peu', 'regulier', 'autre')),
  situation_autre text not null default '' check (char_length(situation_autre) <= 300),
  envies text[] not null default '{}' check (
    cardinality(envies) <= 8 and envies <@ array['cas','humour','numeros_prix','plus_simple','rappel_whatsapp','rien','autre']::text[]),
  envies_autre text not null default '' check (char_length(envies_autre) <= 300),
  profil text not null default '' check (profil in ('', 'etudiant', 'interne', 'medecin', 'soignant', 'hors_sante')),
  commentaire text not null default '' check (char_length(commentaire) <= 1000),
  contact text not null default '' check (char_length(contact) <= 120),
  source text not null default '' check (char_length(source) <= 40)
);
alter table public.avis_reponses enable row level security;

drop policy if exists "avis: tout le monde envoie" on public.avis_reponses;
create policy "avis: tout le monde envoie" on public.avis_reponses for insert to anon, authenticated with check (true);
drop policy if exists "avis: admin lit" on public.avis_reponses;
create policy "avis: admin lit" on public.avis_reponses for select using (public.is_admin());
drop policy if exists "avis: admin supprime" on public.avis_reponses;
create policy "avis: admin supprime" on public.avis_reponses for delete using (public.is_admin());

grant insert on public.avis_reponses to anon, authenticated;
grant select, delete on public.avis_reponses to authenticated;
