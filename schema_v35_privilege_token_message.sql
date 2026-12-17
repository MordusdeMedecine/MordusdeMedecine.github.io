-- Message personnalisé PAR JETON (prioritaire sur le message du privilège)
alter table public.privilege_tokens add column if not exists message text not null default '';
create or replace function public.privilege_peek(p_slug text)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_build_object('ok', true, 'token', k.token, 'label', t.label, 'issue_id', t.issue_id,
      'message', coalesce(nullif(k.message, ''), t.message))
    from public.privilege_tokens k join public.privilege_tickets t on t.id = k.ticket_id
    where k.slug = p_slug and k.used_at is null and k.failed < 5 and t.active),
    jsonb_build_object('ok', false));
$$;
grant execute on function public.privilege_peek(text) to anon, authenticated;
