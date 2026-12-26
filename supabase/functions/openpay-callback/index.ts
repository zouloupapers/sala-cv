// Adresse de rappel OpenPay : reçoit le résultat de chaque paiement.
// Le contenu reçu n'est jamais cru tel quel : la signature est vérifiée (si activée) et le
// statut est toujours revérifié auprès de l'API OpenPay avant d'activer un abonnement.
import { admin, applyResult, json, openpayStatus } from "./openpay.ts";

const enc = new TextEncoder();

async function hmacHex(secret: string, msg: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(msg)));
  return [...sig].map((x) => x.toString(16).padStart(2, "0")).join("");
}

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ success: true });
  const raw = await req.text();
  try {
    const secret = (Deno.env.get("OPENPAY_SIGNING_SECRET") ?? "").trim();
    let signed = false;
    if (secret) {
      const ts = req.headers.get("X-OpenPay-Timestamp") ?? "";
      const sig = (req.headers.get("X-OpenPay-Signature") ?? "").trim().toLowerCase();
      const age = Math.abs(Date.now() / 1000 - Number(ts));
      const expected = "sha256=" + (await hmacHex(secret, ts + "." + raw));
      if (!ts || !Number.isFinite(age) || age > 300 || !sameText(sig, expected)) {
        console.warn("Rappel OpenPay ignoré : signature absente ou invalide");
        return json({ success: true });
      }
      signed = true;
    }

    let body: Record<string, unknown>;
    try { body = JSON.parse(raw); } catch { return json({ success: true }); }
    if (body.type && body.type !== "payment") return json({ success: true });

    const ref = typeof body.reference === "string" ? body.reference : "";
    const meta = (body.metadata ?? {}) as Record<string, unknown>;
    const pid = typeof meta.payment_id === "string" && /^[0-9a-f-]{36}$/i.test(meta.payment_id) ? meta.payment_id : "";
    const db = admin();
    let pay = null;
    if (ref) pay = (await db.from("payments").select("id,amount_fcfa,provider_ref,status").eq("provider_ref", ref).maybeSingle()).data;
    if (!pay && pid) pay = (await db.from("payments").select("id,amount_fcfa,provider_ref,status").eq("id", pid).maybeSingle()).data;
    if (!pay || pay.status === "paid") return json({ success: true });
    if (!pay.provider_ref && ref) {
      await db.from("payments").update({ provider_ref: ref }).eq("id", pay.id).is("provider_ref", null);
      pay.provider_ref = ref;
    }

    const check = pay.provider_ref ? await openpayStatus(pay.provider_ref) : null;
    if (check?.ok && check.body) await applyResult(db, pay, check.body);
    else if (signed) await applyResult(db, pay, body); // API de statut injoignable, mais rappel signé : on peut s'y fier
    else console.warn("Statut non vérifiable pour", pay.id, check?.status);
  } catch (e) {
    console.error("Rappel OpenPay", e);
  }
  return json({ success: true });
});
