-- Achats Google Play (écrits uniquement par la fonction play-verify)
create table if not exists public.play_purchases (
  token text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  issue_id integer not null,
  order_id text,
  created_at timestamptz not null default now()
);
alter table public.play_purchases enable row level security;
