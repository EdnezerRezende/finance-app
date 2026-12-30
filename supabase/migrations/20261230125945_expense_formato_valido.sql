-- Impede que valores cifrados ou tipos desconhecidos voltem a entrar.
alter table public.expense
  add constraint expense_amount_numerico check (amount::text ~ '^-?[0-9]+(\.[0-9]+)?$'),
  add constraint expense_tipo_valido check (type in ('DESPESA', 'ENTRADA'));
