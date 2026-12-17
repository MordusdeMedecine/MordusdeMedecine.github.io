// Courriel récapitulatif envoyé à la rédaction quand un happy hour se termine.
const env = (k) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY");
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const TO = "redaction@mordus2med.com";
const SITE = "https://mordus2med.com";
const fmt = (d) => d ? new Date(d).toLocaleString("fr-FR", { dateStyle: "short", timeStyle: "short", timeZone: "America/Port-au-Prince" }) : "?";

Deno.serve(async (req) => {
  try {
    const sr = await fetch(`${SB}/rest/v1/push_config?key=eq.secret&select=value`, { headers: H });
    const secret = (await sr.json())?.[0]?.value;
    if (!secret || req.headers.get("x-push-secret") !== secret) return new Response("Unauthorized", { status: 401 });
    const brevo = env("BREVO_API_KEY");
    if (!brevo) return new Response(JSON.stringify({ error: "clé Brevo manquante" }), { status: 500 });
    // On « réserve » l'envoi d'abord, pour ne jamais envoyer deux fois.
    const now = new Date().toISOString();
    const claim = await fetch(`${SB}/rest/v1/happy_hour?id=eq.1&enabled=eq.true&recap_sent_at=is.null&ends_at=lte.${encodeURIComponent(now)}`, { method: "PATCH", headers: { ...H, Prefer: "return=representation" }, body: JSON.stringify({ recap_sent_at: now }) });
    const rows = await claim.json().catch(() => []);
    const h = Array.isArray(rows) ? rows[0] : null;
    if (!h) return new Response(JSON.stringify({ skipped: true }), { status: 200 });
    const undo = () => fetch(`${SB}/rest/v1/happy_hour?id=eq.1`, { method: "PATCH", headers: H, body: JSON.stringify({ recap_sent_at: null }) });
    try {
      const lr = await fetch(`${SB}/rest/v1/happy_leads?select=email,whatsapp,ambassador,proofs,created_at,privilege_tokens(slug)&order=created_at.asc&limit=2000`, { headers: H });
      const leads = await lr.json();
      if (!Array.isArray(leads)) throw new Error("leads");
      const n = leads.length, amb = leads.filter((l) => l.ambassador).length, caps = leads.filter((l) => Object.values(l.proofs || {}).some((v) => v && v !== "ok")).length;
      const deliverEnd = h.deliver === "end";
      const rowsHtml = leads.map((l) => {
        const slug = l.privilege_tokens && l.privilege_tokens.slug;
        const link = slug ? `${SITE}/cadeau/?c=${slug}` : "";
        return `<tr><td style="padding:5px 8px;border-bottom:1px solid #e2e8f0">${esc(l.email) || "—"}</td><td style="padding:5px 8px;border-bottom:1px solid #e2e8f0">${esc(l.whatsapp) || "—"}</td><td style="padding:5px 8px;border-bottom:1px solid #e2e8f0;text-align:center">${l.ambassador ? "⭐" : ""}</td><td style="padding:5px 8px;border-bottom:1px solid #e2e8f0;font-size:12px">${link ? `<a href="${esc(link)}">${esc(link)}</a>` : (h.offer_type !== "token" ? esc(h.offer_text) : "")}</td></tr>`;
      }).join("");
      const html = `<div style="font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.55;color:#14213D">
<p style="margin:0 0 8px 0;font-size:18px"><b>⏰ Happy hour terminé : ${esc(h.title || "sans titre")}</b></p>
<p style="margin:0 0 12px 0;color:#475569">${fmt(h.starts_at)} → ${fmt(h.ends_at)} (heure d'Haïti)</p>
<table style="border-collapse:collapse;margin:0 0 14px 0"><tr><td style="padding:3px 14px 3px 0">Contacts recueillis</td><td><b>${n}</b></td></tr><tr><td style="padding:3px 14px 3px 0">Ambassadeurs ⭐</td><td><b>${amb}</b></td></tr><tr><td style="padding:3px 14px 3px 0">Captures reçues</td><td><b>${caps}</b></td></tr></table>
${deliverEnd && n ? `<p style="margin:0 0 10px 0;padding:8px 12px;background:#fef3c7;border-radius:8px"><b>À faire :</b> les cadeaux étaient annoncés « à la fin du happy hour ». Envoie à chaque personne son lien ci-dessous (email ou WhatsApp).</p>` : ""}
${n ? `<table style="border-collapse:collapse;width:100%;font-size:14px"><tr style="background:#f1f5f9;text-align:left"><th style="padding:6px 8px">Email</th><th style="padding:6px 8px">WhatsApp</th><th style="padding:6px 8px">⭐</th><th style="padding:6px 8px">Lien du cadeau</th></tr>${rowsHtml}</table>` : `<p>Personne n'a participé cette fois.</p>`}
<p style="margin:14px 0 0 0;color:#64748b;font-size:13px">Les captures se consultent dans l'administration : Privilèges, ⏰ Happy hour, « Voir les captures ». Pense à « Archiver et vider » avant le prochain happy hour.</p></div>`;
      const payload = { sender: { email: TO, name: "Mordus de Médecine – Site" }, to: [{ email: TO }], subject: `⏰ Happy hour terminé : ${n} contact${n > 1 ? "s" : ""}${amb ? `, ${amb} ambassadeur${amb > 1 ? "s" : ""}` : ""}`, htmlContent: html };
      const r = await fetch("https://api.brevo.com/v3/smtp/email", { method: "POST", headers: { "api-key": brevo, "Content-Type": "application/json", accept: "application/json" }, body: JSON.stringify(payload) });
      if (!r.ok) { console.log("brevo", r.status, (await r.text()).slice(0, 300)); await undo(); return new Response(JSON.stringify({ error: "brevo", status: r.status }), { status: 502 }); }
      return new Response(JSON.stringify({ sent: true, n }), { status: 200 });
    } catch (e) { await undo(); throw e; }
  } catch (e) {
    console.log("happy-recap", String(e));
    return new Response(JSON.stringify({ error: "erreur" }), { status: 500 });
  }
});
