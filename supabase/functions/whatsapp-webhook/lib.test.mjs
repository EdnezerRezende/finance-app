// node --test supabase/functions/whatsapp-webhook/lib.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { dates, isSignatureValid, parseAmount, parseCommand } from "./lib.ts";

test("assinatura", async () => {
  const body = '{"a":"é"}', sig = "sha256=" + createHmac("sha256", "s").update(body).digest("hex");
  assert.equal(await isSignatureValid(body, sig, "s"), true);
  assert.equal(await isSignatureValid(body + " ", sig, "s"), false);
  assert.equal(await isSignatureValid(body, sig, "outro"), false);
  assert.equal(await isSignatureValid(body, null, "s"), false);
  assert.equal(await isSignatureValid(body, sig, ""), false);
});

test("valores", () => {
  const cases = { "50": 50, "50,90": 50.9, "1.234,56": 1234.56, "1,234.56": 1234.56, "1.234": 1234, "0": null, "1,2,3": null, ".": null };
  for (const [k, v] of Object.entries(cases)) assert.equal(parseAmount(k), v, k);
});

test("comandos", () => {
  assert.deepEqual(parseCommand("Despesa 1.234,56 Mercado Extra"), { command: "despesa", value: 1234.56, description: "Mercado Extra" });
  assert.deepEqual(parseCommand("entrada R$ 2000 salário"), { command: "entrada", value: 2000, description: "salário" });
  assert.equal(parseCommand("Últimos").command, "ultimos");
  assert.equal(parseCommand("despesa 0 x").command, "valor_invalido");
  assert.equal(parseCommand("oi").command, "desconhecido");
});

test("datas no horário de Brasília", () => {
  assert.deepEqual(dates(new Date("2027-01-01T01:00:00Z")), { today: "2026-12-31", monthStart: "2026-12-01", nextMonth: "2027-01-01" });
});
