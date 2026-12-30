-- Avisa sobre fatura de cartão e parcela de financiamento que vencem em 1 ou 3 dias.
create or replace function public.daily_card_finance_due_check()
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, group_id, type, title, message, data, expires_at)
  select m.user_id, d.group_id, d.type, d.title,
         d.label || case d.due - current_date when 1 then ' vence amanhã (' else ' vence em 3 dias (' end
           || to_char(d.due, 'DD/MM/YYYY') || ')',
         jsonb_build_object('source_id', d.id, 'due_date', d.due, 'days_until_due', d.due - current_date),
         d.due + interval '1 day'
  from (
    select c.id::text as id, c.group_id, 'credit_card_due' as type, 'Fatura de cartão a vencer' as title,
           'A fatura do cartão "' || c.name || '"' as label, x.day::date as due
    from public.credit_cards c
    cross join generate_series(current_date + 1, current_date + 3, interval '2 days') as x(day)
    where c.is_active and extract(day from x.day) =
      least(c.due_day, extract(day from date_trunc('month', x.day) + interval '1 month - 1 day'))
    union all
    select f.id::text, f.group_id, 'finance_due', 'Parcela de financiamento a vencer',
           'A parcela do ' || f.tipo,
           (f.created_at::date + interval '1 month' * coalesce(array_length(f."parcelasQuitadas", 1), 0))::date
    from public.finances f
    where coalesce(array_length(f."parcelasQuitadas", 1), 0) < coalesce(f."quantidadeParcelas", 0)
  ) d
  join public.group_members m on m.group_id = d.group_id and m.status = 'active'
  where d.due - current_date in (1, 3)
    and not exists (select 1 from public.notifications n
                    where n.user_id = m.user_id and n.type = d.type
                      and coalesce(n.data->>'source_id', n.data->>'finance_id') = d.id
                      and n.data->>'due_date' = d.due::text
                      and n.data->>'days_until_due' = (d.due - current_date)::text);
$$;
revoke execute on function public.daily_card_finance_due_check() from public, anon, authenticated;
select cron.schedule('daily-card-finance-due-check', '5 8 * * *', 'select public.daily_card_finance_due_check()');
alter publication supabase_realtime add table public.notifications;
