// Partes puras do webhook, testáveis sem rede (ver lib.test.mjs).

/** Confere o X-Hub-Signature-256 que a Meta calcula com o App Secret. */
export async function isSignatureValid(rawBody: string, header: string | null, secret: string): Promise<boolean> {
  const hex = header?.match(/^sha256=([0-9a-f]{64})$/)?.[1];
  if (!secret || !hex) return false;
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  const signature = Uint8Array.from(hex.match(/../g)!, (b) => parseInt(b, 16));
  return crypto.subtle.verify("HMAC", key, signature, new TextEncoder().encode(rawBody));
}

/** Aceita 50, 50,90, 1.234,56, 1,234.56 e 1.234. Retorna null se não for valor positivo. */
export function parseAmount(text: string): number | null {
  let t = text;
  if (t.lastIndexOf(",") > t.lastIndexOf(".")) t = t.replaceAll(".", "").replace(",", ".");
  else if (t.includes(",")) t = t.replaceAll(",", "");
  else if (/^\d{1,3}(\.\d{3})+$/.test(t)) t = t.replaceAll(".", "");
  const n = /^\d+(\.\d+)?$/.test(t) ? Math.round(Number(t) * 100) / 100 : NaN;
  return n > 0 && n < 1e9 ? n : null;
}

export interface ParsedCommand { command: string; value?: number; description?: string; code?: string }

export function parseCommand(text: string): ParsedCommand {
  const raw = text.trim();
  const link = raw.match(/^vincular\s+(\d{6})$/i);
  if (link) return { command: "vincular", code: link[1] };

  const entry = raw.match(/^(despesa|entrada)\s+(?:R\$\s*)?([\d.,]+)\s+([\s\S]+)$/i);
  if (entry) {
    const value = parseAmount(entry[2]);
    if (value === null) return { command: "valor_invalido" };
    return { command: entry[1].toLowerCase(), value, description: entry[3].trim().slice(0, 200) };
  }

  const word = raw.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
  if (word === "help") return { command: "ajuda" };
  return { command: ["saldo", "resumo", "ultimos", "cartoes", "ajuda", "desvincular"].includes(word) ? word : "desconhecido" };
}

/** Dia de hoje e limites do mês no horário de Brasília (AAAA-MM-DD). */
export function dates(now = new Date()) {
  const today = now.toLocaleDateString("en-CA", { timeZone: "America/Sao_Paulo" });
  const [y, m] = today.split("-").map(Number);
  const iso = (year: number, month: number) => new Date(Date.UTC(year, month, 1)).toISOString().slice(0, 10);
  return { today, monthStart: iso(y, m - 1), nextMonth: iso(y, m) };
}
