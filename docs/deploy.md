# Deploy

## Ambientes

| Parte | Onde | Como publica |
|---|---|---|
| App web | Netlify, `finance-app-personal` | Automático a cada push na `main` |
| Banco e Edge Function | Supabase, `RFM` | Manual |
| Android e iOS | Não publicados | Ainda com o id `com.example...` e, no Android, assinatura de debug |

**Push ou merge na `main` publica em produção.** Trabalhe em branch.

## App web

`netlify.toml` baixa o Flutter 3.47.1, compila e publica `build/web`. As variáveis `SUPABASE_URL` e `SUPABASE_ANON_KEY` ficam nas configurações do Netlify e entram no pacote publicado. A chave anon é pública por natureza; a `service_role` nunca pode ser usada aqui.

Testar antes de publicar:

```bash
flutter build web --release --dart-define=SUPABASE_URL=<url> --dart-define=SUPABASE_ANON_KEY=<chave-anon>
```

## WhatsApp

1. No Supabase, cadastre os quatro segredos da função (ver [Banco de dados](banco-de-dados.md)). O App Secret fica em Meta for Developers, Configurações do app, Básico.
2. Na Meta, aponte o webhook para `https://<projeto>.supabase.co/functions/v1/whatsapp-webhook`, com o mesmo token de verificação, e assine o campo `messages`.
3. No Netlify, defina `WHATSAPP_NUMBER` (só dígitos, com 55 e DDD) e publique de novo. Sem ela, o botão de vincular fica desativado.
4. Publique o app na Meta. Antes disso ela só entrega os testes do painel, nem as mensagens do administrador. Política, termos e exclusão de dados: `/privacidade.html`, `#termos` e `#exclusao`. Ícone: `docs/meta/icone-app.png`.

Se a função responder 403, o log dela diz se falta a assinatura ou se o App Secret está ausente ou com formato errado.

## Recuperação de senha

O link do e-mail volta para o site. No Supabase, em Authentication, URL Configuration, coloque o endereço publicado em Site URL e em Redirect URLs. O e-mail padrão do Supabase só chega a membros da organização; para outras pessoas, configure um SMTP próprio.

## Banco

Ordem recomendada para qualquer mudança:

1. Exportar esquema e dados com o Supabase CLI (`supabase db dump`) e guardar fora do repositório, que é público.
2. Criar a migração em `supabase/migrations/` e revisar.
3. Aplicar.
4. Conferir os avisos de segurança do Supabase e testar com dois usuários de grupos diferentes.

## Verificação depois de publicar

- [ ] A página abre e o login funciona
- [ ] Transações do mês carregam com valores corretos
- [ ] Criar, editar, marcar como paga e excluir uma transação de teste
- [ ] Editar um financiamento sem erro
- [ ] Usuário fora do grupo não vê os dados

## Voltar atrás

- **App:** no Netlify, em Deploys, publique o deploy anterior.
- **Banco:** migração de reversão ou restauração da exportação feita no passo 1. Confirme no painel se o plano atual tem backup automático.
