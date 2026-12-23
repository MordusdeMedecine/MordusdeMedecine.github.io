-- v48 : prévenir la rédaction (admins) quand quelqu'un s'inscrit au tournoi
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind = any (array['comment','reaction','anecdote','newuser','tournoi']));

create or replace function public.notify_admin_tournoi() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.notifications (user_id, kind, actor, detail, snippet)
    select a.id, 'tournoi', coalesce(nullif(new.fb_name,''), 'Membre'), 'pending', ''
    from public.profiles a where a.role = 'admin';
  return new;
exception when others then
  return new;
end $$;
revoke all on function public.notify_admin_tournoi() from public, anon, authenticated;

drop trigger if exists trg_notify_admin_tournoi on public.tournoi_inscriptions;
create trigger trg_notify_admin_tournoi after insert on public.tournoi_inscriptions
  for each row execute function public.notify_admin_tournoi();

-- rattrapage : inscriptions déjà reçues et pas encore validées
insert into public.notifications (user_id, kind, actor, detail, snippet)
  select a.id, 'tournoi', coalesce(nullif(t.fb_name,''), 'Membre'), 'pending', ''
  from public.tournoi_inscriptions t cross join public.profiles a
  where a.role = 'admin' and not t.validated;
