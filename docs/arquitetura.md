# Arquitetura

> Atualizado em 2026-12-30.

## Visão geral

```mermaid
flowchart LR
  U[Usuário] --> APP[App Flutter web<br/>Netlify]
  APP -->|login, REST, Realtime| SB[(Supabase RFM)]
  CRON[pg_cron] --> SB
  WA[WhatsApp] --> META[Meta Cloud API]
  META --> FN[Edge Function<br/>whatsapp-webhook]
  FN --> SB
```

Não há servidor próprio. O app fala direto com o Supabase, e a proteção dos dados depende das políticas RLS do banco.

## Camadas (`lib/`)

| Pasta | Papel |
|---|---|
| `main.dart` | Inicia o Supabase, registra 11 providers e escolhe entre login e início |
| `config/` | Lê `SUPABASE_URL` e `SUPABASE_ANON_KEY` da compilação |
| `models/` | Conversão entre JSON do banco e objetos |
| `providers/` | Estado da tela e regras (pacote `provider`) |
| `services/` | Acesso ao Supabase, CSV e WhatsApp |
| `screens/`, `widgets/` | Interface |

`GroupProvider`, `NotificationProvider` (via serviço) e os serviços de WhatsApp acessam o Supabase por conta própria; o restante passa por `SupabaseService`.

## Navegação

`HomeScreen` tem cinco abas: Início, Transações, Relatórios, Cartões (`CreditCardSummaryScreen`) e Financiamentos. O menu do perfil leva a Notificações, Grupos e WhatsApp. A importação de CSV abre pela ação rápida "Importar Banco".

## Fluxos

**Inicialização** (`home_screen.dart`): notificações → grupos → seleciona o primeiro grupo → carrega os dados do mês. Sem grupo, pede para criar um. Todo dado financeiro pertence a um grupo.

**Transação:** o formulário grava em `expense`, uma linha por mês repetido. O Realtime de `expense` atualiza os demais aparelhos do grupo.

**CSV:** espera data, descrição e valor, nessa ordem, separados por vírgula ou ponto e vírgula, em UTF-8 ou ANSI. Valor negativo é pagamento. Grava tudo ou nada e ignora o que já existe no cartão.

**WhatsApp:** o banco gera um código de 6 dígitos, válido por 10 minutos; o usuário envia `vincular <código>`; a Edge Function associa o telefone. Comandos: `despesa`, `entrada`, `saldo`, `resumo`, `últimos`, `cartões`, `desvincular`, `ajuda`.

## Proteção dos dados

A antiga criptografia no aparelho foi removida em dezembro de 2026: a chave vinha de dados conhecidos (e-mail e id do grupo) e não protegia de fato. O acesso é controlado pelas políticas RLS e pelas funções do banco.

## Código sem uso

Nenhuma outra parte do app referencia:

- Telas: `add_credit_card`, `add_installment`, `credit_card_details`, `credit_cards`. A `add_purchase` só é aberta por `credit_cards`.
- Serviços: `due_date_notification_service`.
- Outros: `currency_display`, `credit_card_widget`, `notification_list_item`.

As compras parceladas (`Purchase`) usam uma tabela `purchases` que não existe no banco.
