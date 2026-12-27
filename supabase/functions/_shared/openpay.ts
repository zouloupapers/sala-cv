// Outils communs Sala CV : client Supabase serveur, appels à l'API OpenPay et
// application du résultat d'un paiement (abonnement activé, échec ou attente).
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.121.0";

export const OPENPAY_BASE = (Deno.env.get("OPENPAY_BASE_URL") ?? "https://api.openpay-cg.com/v1").replace(/\/+$/, "");

export const cors: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

export function admin(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function asUser(token: string): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
}

export const apiKey = () => (Deno.env.get("OPENPAY_API_KEY") ?? "").trim();

type OpResult = { ok: boolean; status: number; body: Record<string, unknown> | null };

// Délai d'attente : la demande de paiement peut prendre du temps chez l'opérateur.
async function call(path: string, init: RequestInit, ms = 25000): Promise<OpResult> {
  const ctl = new AbortController();
  const t = setTimeout(() => ctl.abort(), ms);
  try {
    const res = await fetch(OPENPAY_BASE + path, {
      ...init,
      signal: ctl.signal,
      headers: { "XO-API-KEY": apiKey(), "Content-Type": "application/json", Accept: "application/json", ...(init.headers ?? {}) },
    });
    let body: Record<string, unknown> | null = null;
    try { body = await res.json(); } catch { body = null; }
    return { ok: res.ok, status: res.status, body };
  } catch (e) {
    return { ok: false, status: 0, body: { error: String(e) } };
  } finally {
    clearTimeout(t);
  }
}

// Demande de paiement : OpenPay envoie la demande de validation sur le téléphone du client.
export function openpayPay(p: {
  amount: number; phone: string; provider: "MTN" | "AIRTEL"; paymentId: string; userId: string;
  name?: string; customerPhone?: string; planId: string;
}): Promise<OpResult> {
  return call("/transaction/payment", {
    method: "POST",
    headers: { "Idempotency-Key": p.paymentId },
    body: JSON.stringify({
      amount: p.amount,
      payment_phone_number: p.phone,
      provider: p.provider,
      customer_external_id: p.userId,
      customer: { name: p.name ?? "", phone: p.customerPhone ?? p.phone },
      metadata: { payment_id: p.paymentId, plan_id: p.planId, site: "salacv" },
    }),
  }, 90000);
}

export function openpayStatus(reference: string): Promise<OpResult> {
  return call("/transaction/status/" + encodeURIComponent(reference), { method: "GET" });
}

export function normStatus(s: unknown): "success" | "failed" | "cancelled" | "pending" {
  const v = String(s ?? "").toLowerCase();
  if (["success", "successful", "succeeded", "paid", "completed"].includes(v)) return "success";
  if (["failed", "failure", "error", "rejected", "declined"].includes(v)) return "failed";
  if (["cancelled", "canceled", "expired", "timeout"].includes(v)) return "cancelled";
  return "pending";
}

type Payment = { id: string; amount_fcfa: number; provider_ref: string | null; status: string };

// Applique un résultat OpenPay (réponse ou statut vérifié) à un paiement de la base.
export async function applyResult(db: SupabaseClient, pay: Payment, r: Record<string, unknown> | null): Promise<string> {
  if (pay.status === "paid") return "paid";
  const st = normStatus(r?.status);
  const ref = (r?.reference as string | undefined) ?? pay.provider_ref ?? null;
  const msg = (r?.message as string | undefined) ?? null;
  if (st === "success") {
    const amount = Number(r?.amount);
    const currency = String(r?.currency ?? "XAF").toUpperCase();
    if (!Number.isFinite(amount) || amount !== pay.amount_fcfa || currency !== "XAF") {
      await db.from("payments").update({ raw: r, message: `À vérifier : montant reçu ${r?.amount} ${currency}` }).eq("id", pay.id);
      console.error("Montant différent pour le paiement", pay.id, r?.amount, currency);
      return "pending";
    }
    const { error } = await db.rpc("confirm_payment", { p_payment_id: pay.id, p_provider_ref: ref, p_raw: r });
    if (error) { console.error("confirm_payment", error); return "pending"; }
    return "paid";
  }
  if (st === "failed" || st === "cancelled") {
    await db.rpc("fail_payment", { p_payment_id: pay.id, p_status: st, p_message: msg, p_raw: r });
    return st;
  }
  await db.from("payments").update({ provider_ref: ref, raw: r, message: msg }).eq("id", pay.id).eq("status", "pending");
  return "pending";
}
