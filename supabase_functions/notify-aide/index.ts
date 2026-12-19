// Prévient la rédaction par courriel quand un visiteur demande de l'aide sur le formulaire d'inscription / connexion.
const env = (k) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY");
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const TO = "redaction@mordus2med.com";
const DIFF = {
  pas_de_courriel: "Je n'ai pas reçu le courriel de confirmation",
  mot_de_passe: "Le site dit que mon e-mail ou mon mot de passe est incorrect",
  nom_utilisateur: "Mon nom d'utilisateur est refusé",
  autre: "Autre difficulté",
};
const COMPTE = {
  aucun: "Aucun compte avec cette adresse",
  non_confirme: "Compte créé, adresse PAS encore confirmée",
  confirme: "Compte créé et confirmé",
};

Deno.serve(async (req) => {
  try {
    const sr = await fetch(`${SB}/rest/v1/push_config?key=eq.secret&select=value`, { headers: H });
    const secret = (await sr.json())?.[0]?.value;
    if (!secret || req.headers.get("x-push-secret") !== secret) return new Response("Unauthorized", { status: 401 });
    const b = await req.json().catch(() => ({}));
    const id = Number(b?.aide_id);
    if (!Number.isInteger(id) || id <= 0) return new Response(JSON.stringify({ error: "bad request" }), { status: 400 });
    const rr = await fetch(`${SB}/rest/v1/aide_inscription?id=eq.${id}&select=*`, { headers: H });
    const r = (await rr.json())?.[0];
    if (!r) return new Response(JSON.stringify({ skipped: true }), { status: 200 });
    const brevo = env("BREVO_API_KEY");
    if (!brevo) return new Response(JSON.stringify({ error: "clé Brevo manquante" }), { status: 500 });
    const wa = String(r.whatsapp || "");
    const waLink = wa ? `<a href="https://wa.me/${wa.replace(/\D/g, "")}">${esc(wa)}</a>` : "non indiqué";
    const when = new Date(r.created_at).toLocaleString("fr-FR", { timeZone: "America/Port-au-Prince", dateStyle: "medium", timeStyle: "short" });
    const row = (k, v) => `<tr><td style="padding:4px 12px 4px 0;color:#64748b;vertical-align:top">${k}</td><td style="padding:4px 0"><b>${v}</b></td></tr>`;
    const html = `<div style="font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.55;color:#14213D">
<p style="margin:0 0 10px 0"><b>🆘 Un visiteur demande de l'aide pour s'inscrire ou se connecter</b></p>
<table style="border-collapse:collapse;font-size:14px">
${row("Prénom", esc(r.prenom || "non indiqué"))}
${row("E-mail", `<a href="mailto:${esc(r.email)}">${esc(r.email)}</a>`)}
${row("WhatsApp", waLink)}
${row("Difficulté", esc(DIFF[r.difficulte] || r.difficulte))}
${row("Son compte", esc(COMPTE[r.compte] || "inconnu"))}
${row("Reçu le", esc(when) + " (heure d'Haïti)")}
</table>
${r.details ? `<div style="border-left:3px solid #0d9488;padding:6px 12px;background:#f0fdfa;margin-top:10px"><i>« ${esc(r.details).replace(/\n/g, "<br>")} »</i></div>` : ""}
<p style="margin:14px 0 0 0;color:#64748b;font-size:13px">Tu peux répondre directement à ce courriel : la réponse part vers son adresse.</p></div>`;
    const payload = {
      sender: { email: TO, name: "Mordus de Médecine – Site" },
      to: [{ email: TO }],
      replyTo: { email: r.email, name: r.prenom || r.email },
      subject: "🆘 Aide inscription : " + (r.prenom || r.email) + " · " + (DIFF[r.difficulte] || r.difficulte),
      htmlContent: html,
    };
    const x = await fetch("https://api.brevo.com/v3/smtp/email", { method: "POST", headers: { "api-key": brevo, "Content-Type": "application/json", accept: "application/json" }, body: JSON.stringify(payload) });
    if (!x.ok) { console.log("brevo", x.status, (await x.text()).slice(0, 300)); return new Response(JSON.stringify({ error: "brevo", status: x.status }), { status: 502 }); }
    return new Response(JSON.stringify({ sent: true }), { status: 200 });
  } catch (e) {
    console.log("notify-aide", String(e));
    return new Response(JSON.stringify({ error: "erreur" }), { status: 500 });
  }
});
