-- v42 : numéro WhatsApp facultatif (inscription, profil, admin). Lisible uniquement par soi ou l'admin (policy existante).
alter table public.profiles add column if not exists whatsapp text;

create or replace function public.wa_clean(p text) returns text
language sql immutable as $$
  select case when p is null or btrim(p) = '' then null
              when regexp_replace(btrim(p), '[\s().-]', '', 'g') ~ '^\+[0-9]{8,15}$' then regexp_replace(btrim(p), '[\s().-]', '', 'g')
              else 'INVALID' end
$$;

create or replace function public.set_my_whatsapp(p_whatsapp text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare w text := public.wa_clean(p_whatsapp);
begin
  if auth.uid() is null then raise exception 'Non connecté'; end if;
  if w = 'INVALID' then raise exception 'Numéro invalide'; end if;
  update public.profiles set whatsapp = w where id = auth.uid();
end $$;
revoke all on function public.set_my_whatsapp(text) from public, anon;
grant execute on function public.set_my_whatsapp(text) to authenticated;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare
  uname text := lower(trim(new.raw_user_meta_data->>'username'));
  fname text := nullif(left(trim(regexp_replace(coalesce(new.raw_user_meta_data->>'first_name', ''), '[<>]', '', 'g')), 40), '');
  st text := new.raw_user_meta_data->>'pro_status';
  sx text := new.raw_user_meta_data->>'sex';
  wa text := public.wa_clean(new.raw_user_meta_data->>'whatsapp');
begin
  if uname is null or uname !~ '^[a-z0-9_.-]{3,30}$' then
    raise exception 'Nom d''utilisateur invalide';
  end if;
  if st is null or st not in ('pro', 'passionne') then st := null; end if;
  if sx is null or sx not in ('F', 'M') then sx := null; end if;
  if wa = 'INVALID' then wa := null; end if;
  insert into public.profiles (id, username, email, user_code, first_name, pro_status, sex, whatsapp)
  values (new.id, uname, new.email, upper(left(uname,4)) || '-01' || nextval('public.user_code_seq'), fname, st, sx, wa);
  return new;
end $$;
