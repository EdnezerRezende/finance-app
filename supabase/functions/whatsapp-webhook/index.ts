import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.0";
import { dates, isSignatureValid, parseCommand } from "./lib.ts";

// trim: um espaço ou quebra de linha colada junto invalidaria a chave.
const env = (name: string) => (Deno.env.get(name) ?? "").trim();
const ACCESS_TOKEN = env("WHATSAPP_ACCESS_TOKEN");
const PHONE_NUMBER_ID = env("WHATSAPP_PHONE_NUMBER_ID");
const VERIFY_TOKEN = env("WHATSAPP_VERIFY_TOKEN");
const APP_SECRET = env("WHATSAPP_APP_SECRET");

const supabase = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));

const brl = (n: number) => n.toLocaleString("pt-BR", { style: "currency", currency: "BRL" });
const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const monthName = () => new Date().toLocaleDateString("pt-BR", { month: "long", year: "numeric", timeZone: "America/Sao_Paulo" });

async function send(to: string, body: string): Promise<void> {
  const res = await fetch(`https://graph.facebook.com/v21.0/${PHONE_NUMBER_ID}/messages`, {
    method: "POST",
    headers: { Authorization: `Bearer ${ACCESS_TOKEN}`, "Content-Type": "application/json" },
    body: JSON.stringify({ messaging_product: "whatsapp", to, type: "text", text: { body } }),
  });
  // Só o status: a resposta pode trazer o telefone da pessoa.
  if (!res.ok) console.error("Falha ao responder no WhatsApp, status", res.status);
}

async function addEntry(type: "DESPESA" | "ENTRADA", userId: string, groupId: string, value: number, text: string) {
  const description = capitalize(text);
  const { error } = await supabase.from("expense").insert({
    type, amount: value.toFixed(2), description, category: "Outros", date: dates().today,
    isPago: type === "ENTRADA", userId, group_id: groupId,
  });
  if (error) throw error;
  return type === "DESPESA"
    ? `✅ *Despesa registrada*\n💸 ${brl(value)} — ${description}`
    : `✅ *Entrada registrada*\n💰 ${brl(value)} — ${description}`;
}

async function monthTotals(groupId: string) {
  const { monthStart, nextMonth } = dates();
  const { data, error } = await supabase.from("expense").select("type, amount, category")
    .eq("group_id", groupId).gte("date", monthStart).lt("date", nextMonth);
  if (error) throw error;
  let income = 0, expenses = 0;
  const byCategory: Record<string, number> = {};
  for (const row of data) {
    const amount = Number(row.amount) || 0;
    if (row.type === "ENTRADA") { income += amount; continue; }
    expenses += amount;
    const category = row.category || "Outros";
    byCategory[category] = (byCategory[category] ?? 0) + amount;
  }
  return { income, expenses, byCategory };
}

async function balance(groupId: string) {
  const { income, expenses } = await monthTotals(groupId);
  const total = income - expenses;
  return `📊 *Saldo de ${monthName()}*\n\n💰 Entradas: ${brl(income)}\n💸 Despesas: ${brl(expenses)}\n━━━━━━━━━━━━━━━\n${total >= 0 ? "✅" : "⚠️"} Saldo: ${brl(total)}`;
}

async function summary(groupId: string) {
  const { income, expenses, byCategory } = await monthTotals(groupId);
  if (!income && !expenses) return "📊 Nenhuma transação encontrada neste mês.";
  const lines = Object.entries(byCategory).sort((a, b) => b[1] - a[1]).map(([c, v]) => `  • ${c}: ${brl(v)}`);
  return `📊 *Resumo de ${monthName()}*\n\n💰 Entradas: ${brl(income)}\n💸 Despesas: ${brl(expenses)}` +
    (lines.length ? `\n\n*Despesas por categoria:*\n${lines.join("\n")}` : "");
}

async function latest(groupId: string) {
  const { data, error } = await supabase.from("expense").select("type, amount, description, date, category")
    .eq("group_id", groupId).order("date", { ascending: false }).limit(10);
  if (error) throw error;
  if (!data.length) return "📋 Nenhuma transação encontrada.";
  return "📋 *Últimas transações:*\n\n" + data.map((r) =>
    `${r.type === "ENTRADA" ? "💰" : "💸"} ${brl(Number(r.amount) || 0)} — ${r.description || "Sem descrição"}\n   📅 ${new Date(r.date).toLocaleDateString("pt-BR", { timeZone: "UTC" })} | ${r.category || "Outros"}`
  ).join("\n\n");
}

async function cards(groupId: string) {
  const { data, error } = await supabase.from("credit_cards").select("name, credit_limit, closing_day, due_day")
    .eq("group_id", groupId).eq("is_active", true);
  if (error) throw error;
  if (!data.length) return "💳 Nenhum cartão de crédito encontrado.";
  return "💳 *Seus cartões:*\n\n" + data.map((c) =>
    `*${c.name}*\n  Limite: ${brl(Number(c.credit_limit) || 0)}\n  Fecha dia ${c.closing_day} | Vence dia ${c.due_day}`).join("\n\n");
}

const HELP = "📱 *Comandos disponíveis:*\n\n💸 *despesa [valor] [descrição]*\n   Ex: despesa 50 mercado\n\n💰 *entrada [valor] [descrição]*\n   Ex: entrada 2000 salário\n\n📊 *saldo*\n   Entradas menos despesas do mês\n\n📊 *resumo*\n   Totais por categoria\n\n📋 *últimos*\n   Últimas 10 transações\n\n💳 *cartões*\n   Seus cartões de crédito\n\n🔗 *desvincular*\n   Remove a conexão\n\n❓ *ajuda*\n   Mostra esta lista";

// deno-lint-ignore no-explicit-any
async function reply(message: any): Promise<string> {
  const from: string = message.from;
  if (message.type !== "text") return "⚠️ No momento, aceito apenas mensagens de texto. Envie *ajuda* para ver os comandos.";
  const cmd = parseCommand(message.text?.body ?? "");

  if (cmd.command === "vincular") {
    const { data, error } = await supabase.rpc("verify_whatsapp_code", { code: cmd.code, phone: from });
    if (error) throw error;
    return data?.length
      ? "✅ WhatsApp vinculado com sucesso!\n\nDigite *ajuda* para ver os comandos disponíveis."
      : "❌ Código inválido ou expirado. Gere um novo código pelo app.";
  }

  const { data, error } = await supabase.rpc("get_whatsapp_integration_by_phone", { phone: from });
  if (error) throw error;
  if (!data?.length) return "⚠️ Seu WhatsApp não está vinculado a nenhuma conta.\n\nAbra o app → Menu → WhatsApp → Vincular e siga as instruções.";
  const { user_id: userId, group_id: groupId } = data[0];

  switch (cmd.command) {
    case "despesa": return addEntry("DESPESA", userId, groupId, cmd.value!, cmd.description!);
    case "entrada": return addEntry("ENTRADA", userId, groupId, cmd.value!, cmd.description!);
    case "saldo": return balance(groupId);
    case "resumo": return summary(groupId);
    case "ultimos": return latest(groupId);
    case "cartoes": return cards(groupId);
    case "ajuda": return HELP;
    case "valor_invalido": return "⚠️ Não entendi o valor. Exemplo: *despesa 50,90 mercado*";
    case "desvincular": {
      const { error } = await supabase.from("whatsapp_integrations")
        .update({ is_active: false, is_verified: false, phone_number: null }).eq("phone_number", from);
      if (error) throw error;
      return "✅ WhatsApp desvinculado com sucesso.";
    }
    default: return "🤔 Comando não reconhecido.\n\nDigite *ajuda* para ver os comandos disponíveis.";
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "GET") {
    const q = new URL(req.url).searchParams;
    const ok = VERIFY_TOKEN && q.get("hub.mode") === "subscribe" && q.get("hub.verify_token") === VERIFY_TOKEN;
    return ok
      ? new Response(q.get("hub.challenge"), { headers: { "Content-Type": "text/plain" } })
      : new Response("Forbidden", { status: 403 });
  }
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });

  // Sem App Secret configurado nada passa: falha fechada.
  const raw = await req.text();
  if (!await isSignatureValid(raw, req.headers.get("x-hub-signature-256"), APP_SECRET)) {
    // Só o formato, nunca o valor.
    console.warn("Assinatura recusada:", JSON.stringify({
      cabecalho: req.headers.has("x-hub-signature-256"),
      appSecret: !APP_SECRET ? "ausente" : /^[0-9a-f]{32}$/.test(APP_SECRET) ? "formato certo" : "formato errado",
    }));
    return new Response("Forbidden", { status: 403 });
  }

  try {
    // deno-lint-ignore no-explicit-any
    const values = (JSON.parse(raw).entry ?? []).flatMap((e: any) => e.changes ?? []).map((c: any) => c.value);
    for (const value of values) {
      if (value?.metadata?.phone_number_id !== PHONE_NUMBER_ID) continue;
      for (const message of value.messages ?? []) {
        const { error } = await supabase.from("whatsapp_processed_messages").insert({ id: message.id });
        if (error?.code === "23505") continue; // reenvio da Meta
        if (error) throw error;
        let text: string;
        try {
          text = await reply(message);
        } catch (e) {
          // Libera o id para a Meta poder reenviar.
          await supabase.from("whatsapp_processed_messages").delete().eq("id", message.id);
          throw e;
        }
        await send(message.from, text).catch(() => console.error("Falha de rede ao responder no WhatsApp"));
      }
    }
    return new Response("ok");
  } catch (e) {
    console.error("Erro no webhook:", (e as { message?: string })?.message);
    return new Response("Internal error", { status: 500 });
  }
});
