# Finanças Pessoais (finance-app)

App Flutter de controle financeiro pessoal e em grupo, com Supabase no backend e versão web no Netlify.

- **Produção:** https://finance-app-personal.netlify.app
- **Backend:** projeto Supabase `RFM` (`sa-east-1`)
- **Estado:** retomado em dezembro de 2026

## O que o app faz

| Área | Observação |
|---|---|
| Login e cadastro por e-mail e senha | Não há recuperação de senha |
| Transações por mês, com repetição mensal e marcação de pago | |
| Relatórios por categoria e receitas x despesas | |
| Cartões e lançamentos, com importação de CSV | Aceita vírgula ou ponto e vírgula, ignora repetidos |
| Financiamentos, consórcios e empréstimos | |
| Grupos (finanças compartilhadas) | Convite por e-mail já cadastrado, com aceite |
| Avisos de vencimento de despesas, faturas e parcelas | Gerados no banco, 1 e 3 dias antes |
| Lançamentos pelo WhatsApp | Depende da configuração da Meta (ver [Deploy](docs/deploy.md)) |
| Dicas financeiras | Regras fixas; não usa IA |

## Rodar localmente

Requer Flutter **3.47.1**, a mesma versão do Netlify.

```bash
flutter pub get
flutter run -d chrome --dart-define=SUPABASE_URL=<url> --dart-define=SUPABASE_ANON_KEY=<chave-anon>
```

As duas variáveis são lidas em tempo de compilação. O app **não** lê arquivos `.env`; para não digitar as chaves, use `--dart-define-from-file=<arquivo.json>` com um arquivo fora do git.

## Testes

```bash
flutter test
```

```bash
node --test supabase/functions/whatsapp-webhook/lib.test.mjs
```

## Documentação

- [Arquitetura](docs/arquitetura.md): camadas, telas, e fluxos
- [Banco de dados](docs/banco-de-dados.md): tabelas, regras de acesso, funções e agendamentos
- [Deploy](docs/deploy.md): Netlify, Supabase, verificação e retorno

### Documentos históricos

Não refletem mais o sistema e servem só de referência: `NETLIFY_SETUP.md`, `lib/database/` e `database/`. Os SQLs dessas pastas divergem do banco real: **não os execute em produção**.
