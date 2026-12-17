// Alerte la rédaction par courriel quand un lecteur signale une anecdote.
const env = (k) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY");
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const TO = "redaction@mordus2med.com";
const REASONS = { patient: "Un patient pourrait être reconnu", offensant: "Propos blessants ou inappropriés", faux: "Information fausse ou trompeuse", autre: "Autre raison" };

Deno.serve(async (req) => {
  try {
    const sr = await fetch(`${SB}/rest/v1/push_config?key=eq.secret&select=value`, { headers: H });
    const secret = (await sr.json())?.[0]?.value;
    if (!secret || req.headers.get("x-push-secret") !== secret) return new Response("Unauthorized", { status: 401 });
    const b = await req.json().catch(() => ({}));
    const id = Number(b?.report_id);
    if (!Number.isInteger(id) || id <= 0) return new Response(JSON.stringify({ error: "bad request" }), { status: 400 });
    const rr = await fetch(`${SB}/rest/v1/anecdote_reports?id=eq.${id}&select=reason,note,user_id,anecdote_id,anecdotes(id,author,body)`, { headers: H });
    const r = (await rr.json())?.[0];
    if (!r) return new Response(JSON.stringify({ skipped: true }), { status: 200 });
    const pr = await fetch(`${SB}/rest/v1/profiles?id=eq.${r.user_id}&select=username,email`, { headers: H });
    const who = (await pr.json())?.[0] || {};
    const brevo = env("BREVO_API_KEY");
    if (!brevo) return new Response(JSON.stringify({ error: "clé Brevo manquante" }), { status: 500 });
    const a = r.anecdotes || {};
    const body = String(a.body || "").slice(0, 700);
    const html = `<div style="font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.55;color:#14213D">
<p style="margin:0 0 6px 0"><b>🚩 Une anecdote a été signalée</b></p>
<p style="margin:0 0 10px 0;color:#475569">Par : ${esc(who.username || "un lecteur")} · Raison : <b>${esc(REASONS[r.reason] || r.reason)}</b></p>
${r.note ? `<p style="margin:0 0 10px 0"><i>« ${esc(r.note)} »</i></p>` : ""}
<div style="border-left:3px solid #c026d3;padding:6px 12px;background:#faf5ff"><b>${esc(a.author || "")}</b><br>${esc(body).replace(/\n/g, "<br>")}${String(a.body || "").length > 700 ? "…" : ""}</div>
<p style="margin:14px 0 0 0;color:#64748b;font-size:13px">Pour agir : Admin, Anecdotes (le signalement y apparaît en rouge). Tu peux dépublier, supprimer ou classer le signalement.</p></div>`;
    const payload = { sender: { email: TO, name: "Mordus de Médecine – Site" }, to: [{ email: TO }], subject: "🚩 Anecdote signalée : " + (REASONS[r.reason] || r.reason), htmlContent: html };
    const x = await fetch("https://api.brevo.com/v3/smtp/email", { method: "POST", headers: { "api-key": brevo, "Content-Type": "application/json", accept: "application/json" }, body: JSON.stringify(payload) });
    if (!x.ok) { console.log("brevo", x.status, (await x.text()).slice(0, 300)); return new Response(JSON.stringify({ error: "brevo", status: x.status }), { status: 502 }); }
    return new Response(JSON.stringify({ sent: true }), { status: 200 });
  } catch (e) {
    console.log("notify-report", String(e));
    return new Response(JSON.stringify({ error: "erreur" }), { status: 500 });
  }
});
