-- Mur des anecdotes : publication automatique + bouton « Signaler » qui prévient la rédaction.

-- 1) Publication automatique : toute nouvelle anecdote est visible tout de suite.
create or replace function public.anecdote_autopublish()
returns trigger language plpgsql as $$
begin
  if new.status = 'pending' then new.status := 'approved'; end if;
  return new;
end $$;
drop trigger if exists anecdotes_autopublish on public.anecdotes;
create trigger anecdotes_autopublish before insert on public.anecdotes for each row execute function public.anecdote_autopublish();

drop policy if exists "anecdotes: ajout" on public.anecdotes;
create policy "anecdotes: ajout" on public.anecdotes for insert
  with check ((user_id = auth.uid()) and (status in ('pending', 'approved')) and (not is_suspended()));

-- Les notifications « nouvelle anecdote » partaient à la validation : elles partent maintenant à la publication.
create or replace function public.notify_on_publish_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and not exists (select 1 from public.notifications where kind = 'anecdote' and anecdote_id = new.id) then
    insert into public.notifications (user_id, kind, anecdote_id, actor, detail, snippet)
      select p.id, 'anecdote', new.id, new.author, case when p.id = new.user_id then 'mine' else '' end, left(new.body, 60) from public.profiles p;
  end if;
  return new;
end $$;
drop trigger if exists anecdotes_notify_insert on public.anecdotes;
create trigger anecdotes_notify_insert after insert on public.anecdotes for each row execute function public.notify_on_publish_insert();

-- 2) Signalements
create table if not exists public.anecdote_reports (
  id bigint generated always as identity primary key,
  anecdote_id bigint not null references public.anecdotes(id) on delete cascade,
  user_id uuid not null,
  reason text not null check (reason in ('patient', 'offensant', 'faux', 'autre')),
  note text not null default '',
  status text not null default 'open' check (status in ('open', 'done')),
  created_at timestamptz not null default now(),
  unique (anecdote_id, user_id)
);
alter table public.anecdote_reports enable row level security;
drop policy if exists "reports: admin lit" on public.anecdote_reports;
create policy "reports: admin lit" on public.anecdote_reports for select using (public.is_admin());
drop policy if exists "reports: admin modifie" on public.anecdote_reports;
create policy "reports: admin modifie" on public.anecdote_reports for update using (public.is_admin()) with check (public.is_admin());
drop policy if exists "reports: admin supprime" on public.anecdote_reports;
create policy "reports: admin supprime" on public.anecdote_reports for delete using (public.is_admin());

create or replace function public.report_call(p_id bigint)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare u text; s text;
begin
  select value into u from public.push_config where key = 'url';
  select value into s from public.push_config where key = 'secret';
  if u is null or s is null then return; end if;
  perform net.http_post(url := replace(u, 'push-send', 'notify-report'), headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', s), body := jsonb_build_object('report_id', p_id), timeout_milliseconds := 30000);
exception when others then null;
end $$;
revoke all on function public.report_call(bigint) from public;

create or replace function public.anecdote_report(p_id bigint, p_reason text, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.anecdotes; rid bigint;
begin
  if uid is null then return jsonb_build_object('ok', false, 'reason', 'login'); end if;
  if public.is_suspended() then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if p_reason not in ('patient', 'offensant', 'faux', 'autre') then return jsonb_build_object('ok', false, 'reason', 'reason'); end if;
  select * into a from public.anecdotes where id = p_id and status = 'approved';
  if not found then return jsonb_build_object('ok', false, 'reason', 'gone'); end if;
  if a.user_id = uid then return jsonb_build_object('ok', false, 'reason', 'own'); end if;
  if (select count(*) from public.anecdote_reports where user_id = uid and created_at > now() - interval '1 day') >= 10 then
    return jsonb_build_object('ok', false, 'reason', 'limit'); end if;
  insert into public.anecdote_reports (anecdote_id, user_id, reason, note) values (p_id, uid, p_reason, left(coalesce(p_note, ''), 300))
    on conflict (anecdote_id, user_id) do nothing returning id into rid;
  if rid is null then return jsonb_build_object('ok', false, 'reason', 'already'); end if;
  perform public.report_call(rid);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.anecdote_report(bigint, text, text) from public;
grant execute on function public.anecdote_report(bigint, text, text) to authenticated;
