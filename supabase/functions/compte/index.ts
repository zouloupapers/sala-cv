// Création d'un compte Sala CV par numéro de téléphone et mot de passe, sans SMS ni e-mail.
// Le compte est confirmé tout de suite ; le site se connecte ensuite avec signInWithPassword.
import { admin, cors, json } from "./openpay.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non autorisée" }, 405);
  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return json({ error: "Requête invalide" }, 400); }

  const nom = String(b.nom ?? "").trim().replace(/\s+/g, " ");
  let tel = String(b.telephone ?? "").replace(/\D/g, "");
  if (tel.length === 9) tel = "242" + tel;
  const password = String(b.password ?? "");
  if (nom.length < 2 || nom.length > 120) return json({ error: "Indiquez votre prénom et votre nom." }, 400);
  if (!/^242\d{9}$/.test(tel)) return json({ error: "Indiquez un numéro congolais à 9 chiffres, par exemple 06 512 34 78." }, 400);
  if (password.length < 6 || password.length > 72) return json({ error: "Le mot de passe doit faire 6 caractères au moins." }, 400);

  const db = admin();
  const { error } = await db.auth.admin.createUser({
    email: `${tel}@telephone.salacv.app`,
    password,
    email_confirm: true,
    user_metadata: { nom, telephone: "+" + tel },
  });
  if (error) {
    const m = `${error.message ?? ""} ${(error as { code?: string }).code ?? ""}`;
    if (/already|registered|exists|duplicate|unique/i.test(m)) {
      return json({ error: "Ce numéro a déjà un compte. Choisissez « Se connecter ».", code: "exists" }, 409);
    }
    console.error("createUser", error);
    return json({ error: "Le compte n'a pas pu être créé. Réessayez dans un instant." }, 500);
  }
  return json({ ok: true }, 201);
});
