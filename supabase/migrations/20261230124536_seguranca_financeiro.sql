-- Fecha brechas de acesso nas tabelas do financeiro.

-- 1. Grupos: ninguém entra sozinho em grupo alheio; convite e aceite passam por função.
create or replace function public.is_group_admin(p_group_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.groups g where g.id = p_group_id and g.created_by = auth.uid())
      or exists (select 1 from public.group_members m
                 where m.group_id = p_group_id and m.user_id = auth.uid()
                   and m.role = 'admin' and m.status = 'active');
$$;

alter policy group_members_insert on public.group_members with check (
  user_id = auth.uid()
  and exists (select 1 from public.groups g where g.id = group_id and g.created_by = auth.uid()));
alter policy group_members_update on public.group_members
  using (public.is_group_admin(group_id)) with check (public.is_group_admin(group_id));
alter policy group_members_delete on public.group_members
  using (user_id = auth.uid() or public.is_group_admin(group_id));
alter table public.group_members add constraint group_members_role_check
  check (role in ('admin', 'member', 'viewer'));

create or replace function public.invite_to_group(p_group_id uuid, p_email text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_user uuid;
begin
  if not public.is_group_admin(p_group_id) then
    raise exception 'Só um administrador do grupo pode convidar';
  end if;
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'Não há conta com esse e-mail. Peça para a pessoa se cadastrar primeiro';
  end if;
  insert into public.group_members (group_id, user_id, role, status, invited_by, user_email)
  values (p_group_id, v_user, 'member', 'pending', auth.uid(), lower(trim(p_email)))
  on conflict (group_id, user_id) do nothing;
  if not found then
    raise exception 'Essa pessoa já está no grupo ou já foi convidada';
  end if;
end $$;

create or replace function public.respond_to_group_invite(p_group_id uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_accept then
    update public.group_members set status = 'active', joined_at = now()
    where group_id = p_group_id and user_id = auth.uid() and status = 'pending';
  else
    delete from public.group_members
    where group_id = p_group_id and user_id = auth.uid() and status = 'pending';
  end if;
  if not found then
    raise exception 'Convite não encontrado ou já respondido';
  end if;
end $$;

create or replace function public.my_group_invites()
returns table (group_id uuid, group_name text, invited_by text)
language sql stable security definer set search_path = '' as $$
  select m.group_id, g.name::text, u.email::text
  from public.group_members m
  join public.groups g on g.id = m.group_id
  left join auth.users u on u.id = m.invited_by
  where m.user_id = auth.uid() and m.status = 'pending';
$$;

-- 2. Lançamentos só podem ser gravados em grupo do qual a pessoa participa.
alter policy expense_insert on public.expense with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()::text));
alter policy expense_update on public.expense with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()::text));
alter policy finances_insert on public.finances with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()));
alter policy finances_update on public.finances with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()));
alter policy cartao_insert on public.cartao with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()));
alter policy cartao_update on public.cartao with check (
  public.is_member_of_group(group_id) or (group_id is null and "userId" = auth.uid()));

-- 3. Notificação para outra pessoa só se ela também for membro ativo do grupo.
alter policy "Group members can create notifications for group" on public.notifications with check (
  public.is_member_of_group(group_id)
  and exists (select 1 from public.group_members gm
              where gm.group_id = notifications.group_id
                and gm.user_id = notifications.user_id and gm.status = 'active'));

-- 4. WhatsApp: o código nasce no banco, expira em 10 minutos e só vale para grupo próprio.
alter table public.whatsapp_integrations add column if not exists verification_expires_at timestamptz;
update public.whatsapp_integrations set verification_code = null where verification_code is not null;
create unique index if not exists whatsapp_integrations_code_key
  on public.whatsapp_integrations (verification_code) where verification_code is not null;
alter policy whatsapp_select on public.whatsapp_integrations using (user_id = auth.uid());

create or replace function public.create_whatsapp_link_code(p_group_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  if not public.is_member_of_group(p_group_id) then
    raise exception 'Você não participa deste grupo';
  end if;
  update public.whatsapp_integrations set verification_code = null where verification_expires_at < now();
  v_code := lpad((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000)::text, 6, '0');
  insert into public.whatsapp_integrations
    (user_id, group_id, verification_code, verification_expires_at, is_verified, is_active)
  values (auth.uid(), p_group_id, v_code, now() + interval '10 minutes', false, true)
  on conflict (user_id, group_id) do update
    set verification_code = excluded.verification_code,
        verification_expires_at = excluded.verification_expires_at,
        is_verified = false, is_active = true, phone_number = null;
  return v_code;
end $$;

create or replace function public.verify_whatsapp_code(code text, phone text)
returns table (integration_id uuid, user_id uuid, group_id uuid)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare v_id uuid;
begin
  select wi.id into v_id from public.whatsapp_integrations wi
  where wi.verification_code = code and wi.is_active and not wi.is_verified
    and wi.verification_expires_at > now();
  if v_id is null then return; end if;
  -- Um telefone aponta para um único grupo.
  update public.whatsapp_integrations wi set is_active = false, is_verified = false, phone_number = null
  where wi.phone_number = phone and wi.id <> v_id;
  return query
  update public.whatsapp_integrations wi
  set is_verified = true, phone_number = phone, verified_at = now(),
      verification_code = null, verification_expires_at = null
  where wi.id = v_id
  returning wi.id, wi.user_id, wi.group_id;
end $$;

-- Quem saiu do grupo perde o acesso também pelo WhatsApp.
create or replace function public.get_whatsapp_integration_by_phone(phone text)
returns table (integration_id uuid, user_id uuid, group_id uuid, is_verified boolean, is_active boolean)
language sql stable security definer set search_path = '' as $$
  select wi.id, wi.user_id, wi.group_id, wi.is_verified, wi.is_active
  from public.whatsapp_integrations wi
  join public.group_members m on m.group_id = wi.group_id and m.user_id = wi.user_id and m.status = 'active'
  where wi.phone_number = phone and wi.is_active and wi.is_verified
  limit 1;
$$;

-- A Meta reenvia mensagens; guardar o id evita lançamento em dobro.
create table if not exists public.whatsapp_processed_messages (
  id text primary key, received_at timestamptz not null default now());
alter table public.whatsapp_processed_messages enable row level security;
revoke all on public.whatsapp_processed_messages from anon, authenticated;
grant all on public.whatsapp_processed_messages to service_role;

-- 5. Contagem de notificações: só as próprias, qualquer que seja o parâmetro.
create or replace function public.get_unread_notifications_count(p_user_id uuid default null)
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::integer from public.notifications
  where user_id = auth.uid() and is_read = false and (expires_at is null or expires_at > now());
$$;

-- 6. Avisos de vencimento: só membros ativos (não convidados) e só despesas em aberto.
do $$
declare d text;
begin
  d := pg_get_functiondef('public.create_expense_due_notification()'::regprocedure);
  d := replace(d, 'WHERE group_id = NEW.group_id', 'WHERE group_id = NEW.group_id AND status = ''active''');
  d := replace(d, 'IF NEW.type = ''ENTRADA'' THEN', 'IF NEW.type = ''ENTRADA'' OR NEW."isPago" THEN');
  execute d;
  d := pg_get_functiondef('public.daily_expense_due_check()'::regprocedure);
  d := replace(d, 'WHERE group_id = expense_record.group_id', 'WHERE group_id = expense_record.group_id AND status = ''active''');
  d := replace(d, 'AND e.type != ''ENTRADA''', 'AND e.type != ''ENTRADA'' AND NOT e."isPago"');
  execute d;
end $$;

-- 7. Permissões: visitante sem login não toca no financeiro nem executa funções.
do $$
declare t text; f regprocedure;
begin
  foreach t in array array['cartao','categories','credit_card_transactions','credit_cards','expense',
    'expense_monitoring_log','feature_toggles','finances','group_members','groups','notifications',
    'usuario','whatsapp_integrations'] loop
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke truncate, references, trigger on public.%I from authenticated', t);
  end loop;
  for f in select p.oid::regprocedure from pg_proc p
           where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
             and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;
revoke update on public.group_members from authenticated;
grant update (role) on public.group_members to authenticated;
revoke insert, update on public.whatsapp_integrations from authenticated;

grant execute on function
  public.is_member_of_group(uuid), public.is_group_admin(uuid), public.get_user_group_ids(),
  public.invite_to_group(uuid, text), public.respond_to_group_invite(uuid, boolean), public.my_group_invites(),
  public.create_whatsapp_link_code(uuid), public.get_unread_notifications_count(uuid),
  public.mark_notifications_as_read(bigint[]), public.clean_expired_notifications(),
  public.is_feature_enabled(text)
to authenticated;
