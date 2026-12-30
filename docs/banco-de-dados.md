# Banco de dados

> Lido direto do projeto Supabase `RFM` em 2026-12-30. PostgreSQL 15.8, região `sa-east-1`.

O banco é **compartilhado com outro sistema**. Nenhuma mudança deve ser feita no projeto inteiro sem considerar os dois.

## Tabelas do finance-app

| Tabela | Conteúdo |
|---|---|
| `groups` | Grupo de finanças; o dono é `created_by` |
| `group_members` | Usuário, papel (`admin`, `member`, `viewer`) e situação |
| `expense` | Transações: `type` é `DESPESA` ou `ENTRADA`; `amount` é texto |
| `categories` | Categorias globais, só leitura para o app |
| `credit_cards` | Cadastro de cartões |
| `credit_card_transactions` | Lançamentos de cartão por mês de referência |
| `finances` | Financiamentos, consórcios e empréstimos |
| `cartao` | Modelo antigo de parcelas; ainda consultado pelo app |
| `notifications` | Avisos por usuário |
| `whatsapp_integrations` | Telefone vinculado a usuário e grupo |
| `whatsapp_processed_messages` | Mensagens já tratadas, para não lançar em dobro |
| `feature_toggles` | `whatsapp_proactive_notifications` e `whatsapp_audio_transcription`, ambos desligados |
| `usuario` | Perfil (`userId`, `email`, `fcmtoken`) |
| `expense_monitoring_log` | Registro de cada execução agendada |

```mermaid
erDiagram
  groups ||--o{ group_members : tem
  groups ||--o{ expense : tem
  groups ||--o{ finances : tem
  groups ||--o{ credit_cards : tem
  credit_cards ||--o{ credit_card_transactions : tem
  groups ||--o{ whatsapp_integrations : tem
  groups ||--o{ notifications : tem
```

As colunas `userId` (camelCase) e `user_id` convivem: `expense`, `finances`, `cartao` e `usuario` usam a primeira.

## Regras de acesso

RLS está ativo em todas as tabelas. No finance-app, o acesso segue a participação ativa no grupo (`is_member_of_group`) ou a autoria do registro. Notificações e perfil são só do próprio usuário. Entrar em grupo só é possível por convite: `invite_to_group`, `my_group_invites` e `respond_to_group_invite`. O código do WhatsApp sai de `create_whatsapp_link_code`. Visitante sem login não acessa as tabelas financeiras.

## Automação

| Item | O que faz |
|---|---|
| Gatilho em `expense` | Avisa os membros quando a despesa vence em 1 ou 3 dias |
| Gatilho em `finances` | Avisa sobre a próxima parcela |
| Gatilho em `group_members` | Avisa sobre convite pendente |
| Gatilho em `credit_card_transactions` | Marca valor negativo como pagamento |
| `daily-expense-due-check` | 08:00 UTC (05:00 em Brasília) |
| `evening-expense-due-check` | 18:00 UTC (15:00 em Brasília) |
| `daily-card-finance-due-check` | 08:05 UTC: faturas e parcelas que vencem em 1 ou 3 dias |

`expense` e `notifications` estão publicadas no Realtime.

## Edge Function

`whatsapp-webhook` (`supabase/functions/`) recebe mensagens da Meta Cloud API. Usa os segredos `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_VERIFY_TOKEN` e `WHATSAPP_APP_SECRET`. Sem o último, recusa todas as mensagens. É publicada sem verificação de JWT porque valida a assinatura da Meta.

## Migrações

As migrações a partir de 2026-12-30 estão em `supabase/migrations/`; as anteriores existem só no Supabase. Antes da correção de segurança foi feita uma cópia das tabelas no esquema `backup_20261230`, sem acesso pela API. As tabelas mais antigas (`expense`, `groups`, `finances`, `cartao`) foram criadas antes desse registro, portanto **as migrações sozinhas não recriam o banco**: é preciso exportar o esquema completo.
