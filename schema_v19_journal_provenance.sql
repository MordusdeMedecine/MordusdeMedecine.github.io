-- Journal des visites (admin) : ajoute l'origine du clic (referrer de la session)
create or replace function public.admin_track_recent()
 returns json language plpgsql stable security definer set search_path to 'public'
as $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return (select coalesce(json_agg(r), '[]'::json) from (
    select e.at, e.type, e.label, e.session_id, p.username who, s.device, s.os, s.browser,
           s.active_s, s.started_at, s.last_seen, s.tz, s.lang, s.referrer
    from public.visit_events e
    left join public.visit_sessions s on s.id = e.session_id
    left join public.profiles p on p.id = e.user_id
    where coalesce(p.role, '') <> 'admin'
      and (s.user_id is null or s.user_id not in (select id from public.profiles where role = 'admin'))
    order by e.at desc limit 80) r);
end $function$;
