// Paiement Mobile Money (MTN, Airtel) via OpenPay.
// action "start" : crée le paiement en base (montant fixé par la formule) puis envoie la demande au téléphone.
// action "status" : renvoie l'état du paiement et le revérifie auprès d'OpenPay s'il est en attente.
import { admin, apiKey, applyResult, asUser, cors, json, openpayPay, openpayStatus } from "./openpay.ts";

const PLANS = ["essentiel", "illimite", "accompagnement"];

function friendly(status: number, body: Record<string, unknown> | null): string {
  const code = String(body?.code ?? "");
  if (status === 400) return "L'opérateur a refusé la demande. Vérifiez le numéro et l'opérateur choisis.";
  if (status === 429) return "Trop de demandes en même temps. Réessayez dans une minute.";
  if (status === 409 || code === "PLATFORM_BLOCKED") return "Le paiement est momentanément indisponible. Écrivez-nous sur WhatsApp.";
  if (status === 401 || status === 403) return "Le paiement est momentanément indisponible. Écrivez-nous sur WhatsApp.";
  if (status === 0) return "Le service de paiement ne répond pas. Réessayez dans un instant.";
  return "Le paiement n'a pas pu être lancé. Réessayez dans un instant.";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée" }, 405);

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return json({ error: "Connectez-vous pour payer." }, 401);
  const db = admin();
  const { data: auth, error: authErr } = await db.auth.getUser(token);
  const user = auth?.user;
  if (authErr || !user) return json({ error: "Votre session a expiré : reconnectez-vous." }, 401);

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return json({ error: "Requête invalide" }, 400); }

  if (b.action === "status") {
    const id = String(b.payment_id ?? "");
    if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: "Paiement inconnu" }, 400);
    const { data: pay } = await db.from("payments").select("id,amount_fcfa,provider_ref,status,message")
      .eq("id", id).eq("user_id", user.id).maybeSingle();
    if (!pay) return json({ error: "Paiement inconnu" }, 404);
    if (pay.status !== "pending") return json({ status: pay.status, message: pay.message });
    if (pay.provider_ref && apiKey()) {
      const r = await openpayStatus(pay.provider_ref);
      if (r.ok && r.body) return json({ status: await applyResult(db, pay, r.body), message: r.body.message ?? null });
    }
    return json({ status: "pending", message: pay.message });
  }

  if (b.action === "start") {
    if (!apiKey()) {
      return json({ error: "paiement_inactif", message: "Le paiement Mobile Money ouvre très bientôt." }, 503);
    }
    const plan = String(b.plan_id ?? "");
    const op = String(b.operator ?? "").toLowerCase();
    let msisdn = String(b.msisdn ?? "").replace(/\D/g, "");
    if (msisdn.length === 9) msisdn = "242" + msisdn;
    if (!PLANS.includes(plan)) return json({ error: "Formule inconnue." }, 400);
    if (op !== "mtn" && op !== "airtel") return json({ error: "Choisissez MTN MoMo ou Airtel Money." }, 400);
    if (!/^242\d{9}$/.test(msisdn)) return json({ error: "Indiquez le numéro Mobile Money à 9 chiffres, par exemple 06 512 34 78." }, 400);

    const { data: pid, error: reqErr } = await asUser(token).rpc("request_payment", {
      p_plan_id: plan, p_operator: op, p_msisdn: "+" + msisdn,
    });
    if (reqErr || !pid) return json({ error: reqErr?.message ?? "Le paiement n'a pas pu être créé." }, 400);

    const { data: pay } = await db.from("payments").select("id,amount_fcfa,provider_ref,status").eq("id", pid).single();
    const { data: prof } = await db.from("profiles").select("nom,telephone").eq("id", user.id).maybeSingle();
    const r = await openpayPay({
      amount: pay!.amount_fcfa, phone: msisdn, provider: op === "mtn" ? "MTN" : "AIRTEL", paymentId: pid as string,
      userId: user.id, name: prof?.nom, customerPhone: (prof?.telephone ?? "").replace(/\D/g, ""), planId: plan,
    });
    if (r.status === 0) {
      // Pas de réponse à temps (réseau ou opérateur lent) : la demande est peut-être partie.
      // On ne la marque pas en échec : l'avis de paiement d'OpenPay (rappel) tranchera.
      console.error("OpenPay payment sans réponse", pid, r.body);
      await db.from("payments").update({ message: "En attente de la confirmation de l'opérateur." }).eq("id", pid).eq("status", "pending");
      return json({ payment_id: pid, status: "pending", message: "Si vous avez reçu la demande sur votre téléphone, validez-la : votre formule s'activera dès la confirmation." });
    }
    if (!r.ok || !r.body) {
      console.error("OpenPay payment", r.status, r.body);
      await db.rpc("fail_payment", {
        p_payment_id: pid, p_status: "failed", p_message: String(r.body?.error ?? `HTTP ${r.status}`), p_raw: r.body,
      });
      return json({ payment_id: pid, status: "failed", message: friendly(r.status, r.body) }, 502);
    }
    const ref = (r.body.reference as string | undefined) ?? null;
    await db.from("payments").update({ provider_ref: ref, raw: r.body, message: r.body.message ?? null }).eq("id", pid);
    const status = await applyResult(db, { ...pay!, provider_ref: ref }, r.body);
    return json({ payment_id: pid, status, message: r.body.message ?? null });
  }

  return json({ error: "Action inconnue" }, 400);
});
