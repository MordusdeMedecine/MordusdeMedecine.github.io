// Vœux de don : formulaire → email de confirmation → notification à La Rédaction. Aucun paiement.
const env = (k: string) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY"), BREVO = env("BREVO_API_KEY");
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const TBL = `${SB}/rest/v1/don_voeux`, SITE = "https://mordus2med.com", TO = "redaction@mordus2med.com";
const ORIGINS = [SITE, "https://www.mordus2med.com"];
const cors = (req: Request) => { const o = req.headers.get("origin") || ""; return { "Access-Control-Allow-Origin": ORIGINS.includes(o) ? o : SITE, "Access-Control-Allow-Headers": "content-type, apikey, authorization", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }; };
const json = (req: Request, b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors(req), "Content-Type": "application/json" } });
const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const sha = async (s: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)))).map((b) => b.toString(16).padStart(2, "0")).join("");
const isoAgo = (min: number) => new Date(Date.now() - min * 60000).toISOString();
const rows = async (q: string) => { const r = await fetch(`${TBL}?${q}`, { headers: H }); if (!r.ok) throw new Error(`db ${r.status}`); return await r.json(); };
const gdes = (n: number) => `${n.toLocaleString("fr-FR")} G`;
const send = (body: unknown) => fetch("https://api.brevo.com/v3/smtp/email", { method: "POST", headers: { "api-key": BREVO, "Content-Type": "application/json" }, body: JSON.stringify(body) });
const box = (title: string, inner: string) => `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="color-scheme" content="light only"></head><body style="margin:0;background:#ead9bd;padding:18px 10px;font-family:Arial,sans-serif"><div style="max-width:560px;margin:auto;background:#fbf3e4;border-radius:22px;overflow:hidden;color:#5b3a29"><div style="background:#5b3a29;padding:20px;text-align:center"><div style="font-size:11px;letter-spacing:.2em;color:#e0a62e">MORDUS DE MÉDECINE</div><div style="font:bold 23px Georgia,serif;color:#fff7e8;padding-top:6px">${title}</div></div><div style="padding:22px 20px;font-size:15px;line-height:1.6">${inner}</div></div></body></html>`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(req) });
  if (req.method !== "POST") return json(req, { ok: false }, 405);
  try {
    const b = await req.json().catch(() => ({}));
    if (b?.action === "wish") {
      // pot de miel + délai minimum contre les robots
      if (String(b.website || "") !== "" || Number(b.t || 0) < 2500) return json(req, { ok: true });
      const name = String(b.name || "").replace(/\s+/g, " ").trim(), email = String(b.email || "").trim().toLowerCase(), amount = Math.round(Number(b.amount));
      if (name.length < 2 || name.length > 80) return json(req, { ok: false, reason: "name" }, 400);
      if (email.length > 254 || !/^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]{2,}$/.test(email)) return json(req, { ok: false, reason: "email" }, 400);
      if (!(amount >= 50 && amount <= 1000000)) return json(req, { ok: false, reason: "amount" }, 400);
      const iph = (await sha(((req.headers.get("x-forwarded-for") || "").split(",")[0].trim() || "?") + KEY)).slice(0, 32);
      // limites : 3 vœux / heure / adresse IP, 3 / jour / email, 30 / heure au total
      if ((await rows(`select=id&ip_hash=eq.${iph}&created_at=gte.${isoAgo(60)}`)).length >= 3 || (await rows(`select=id&email=eq.${encodeURIComponent(email)}&created_at=gte.${isoAgo(1440)}`)).length >= 3 || (await rows(`select=id&created_at=gte.${isoAgo(60)}`)).length >= 30) return json(req, { ok: false, reason: "limit" }, 429);
      const ins = await fetch(TBL, { method: "POST", headers: { ...H, Prefer: "return=representation" }, body: JSON.stringify({ name, email, amount_htg: amount, ip_hash: iph }) });
      const row = (await ins.json().catch(() => []))?.[0];
      if (!row?.token) return json(req, { ok: false, reason: "server" }, 500);
      const link = `${SITE}/?tab=don&c=${row.token}`;
      // le nom saisi n'est pas repris ici : l'adresse n'est pas encore vérifiée
      const r = await send({ sender: { id: 2 }, to: [{ email }], subject: "Confirme ton vœu de don 💝", tags: ["don-confirm"], htmlContent: box("Confirme ton vœu de don", `Bonjour,<br><br>Un vœu de don de <b>${gdes(amount)}</b> a été annoncé avec cette adresse. Si c'est bien toi, confirme-le :<p style="text-align:center"><a href="${link}" style="display:inline-block;background:#c2603a;color:#fff;font-weight:bold;text-decoration:none;padding:14px 26px;border-radius:999px">Confirmer mon vœu</a></p><p style="font-size:13px;color:#8a6a4b">Aucun paiement ne t'est demandé. Si tu n'as rien demandé, ignore ce message.</p>`) });
      if (!r.ok) { console.log("brevo confirm", r.status); return json(req, { ok: false, reason: "mail" }, 502); }
      return json(req, { ok: true });
    }
    if (b?.action === "confirm") {
      const token = String(b.token || "");
      if (!/^[0-9a-f-]{36}$/i.test(token)) return json(req, { ok: false, reason: "invalid" }, 400);
      // on réserve la confirmation : une seule notification par vœu
      const up = await fetch(`${TBL}?token=eq.${token}&confirmed_at=is.null`, { method: "PATCH", headers: { ...H, Prefer: "return=representation" }, body: JSON.stringify({ confirmed_at: new Date().toISOString() }) });
      const v = (await up.json().catch(() => []))?.[0];
      if (!v) return (await rows(`select=id&token=eq.${token}`)).length ? json(req, { ok: true }) : json(req, { ok: false, reason: "invalid" }, 404);
      const r = await send({ sender: { id: 2 }, to: [{ email: TO }], replyTo: { email: v.email }, subject: `💝 Vœu de don : ${gdes(v.amount_htg)}`, tags: ["don-voeu"], htmlContent: box("Nouveau vœu de don", `<b>Nom :</b> ${esc(v.name)}<br><b>Email (confirmé) :</b> ${esc(v.email)}<br><b>Montant annoncé :</b> ${gdes(v.amount_htg)}<br><br>Après examen, réponds à ce message pour envoyer les coordonnées, si tu le souhaites.`) });
      if (!r.ok) { console.log("brevo notify", r.status); await fetch(`${TBL}?id=eq.${v.id}`, { method: "PATCH", headers: H, body: JSON.stringify({ confirmed_at: null }) }); return json(req, { ok: false, reason: "server" }, 502); }
      return json(req, { ok: true });
    }
    return json(req, { ok: false }, 400);
  } catch (e) {
    console.log("don error", String(e));
    return json(req, { ok: false, reason: "server" }, 500);
  }
});
