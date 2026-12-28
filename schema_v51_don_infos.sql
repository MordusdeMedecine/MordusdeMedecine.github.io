-- Informations du donateur, après acceptation du vœu. Accès : fonction serveur seulement.
alter table public.don_voeux add column if not exists accept_token uuid not null default gen_random_uuid();
create table if not exists public.don_infos (
  voeu_id uuid primary key references public.don_voeux(id) on delete cascade,
  donor_type text not null,
  name text not null,
  country text not null,
  id_number text not null,
  phone text not null,
  code_hash text,
  code_sent_at timestamptz,
  sends integer not null default 0,
  attempts integer not null default 0,
  verified_at timestamptz
);
alter table public.don_infos enable row level security;
