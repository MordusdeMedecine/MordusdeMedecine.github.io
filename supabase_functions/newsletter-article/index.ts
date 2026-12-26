// Infolettre : envoie chaque nouvel article du blog aux abonnés confirmés AVANT sa parution. Appelée par cron, sans doublon.
const env = (k: string) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY"), BREVO = env("BREVO_API_KEY");
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const SITE = "https://mordus2med.com", MAX_PER_RUN = 40;

const db = (q: string, init: RequestInit = {}) => fetch(`${SB}/rest/v1/${q}`, { ...init, headers: { ...H, ...(init.headers || {}) } });
const rows = async (q: string) => { const r = await db(q); if (!r.ok) throw new Error(`db ${r.status}`); return await r.json(); };
const dec = (s: string) => s.replace(/&#39;|&#x27;/g, "'").replace(/&quot;/g, '"').replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const meta = (h: string, key: string) => dec(h.match(new RegExp(`(?:property|name)="${key}" content="([^"]*)"`))?.[1] ?? "");

function mail(a: { title: string; desc: string; image: string; url: string }, unsub: string) {
  const img = a.image ? `<tr><td><a href="${a.url}"><img src="${esc(a.image)}" alt="" width="100%" style="display:block;width:100%;height:auto;border-radius:14px 14px 0 0"></a></td></tr>` : "";
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"></head><body bgcolor="#ead9bd" style="margin:0;padding:0;background:#ead9bd"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#ead9bd"><tr><td align="center" style="padding:18px 10px"><table role="presentation" width="560" cellpadding="0" cellspacing="0" bgcolor="#fbf3e4" style="width:100%;max-width:560px;background:#fbf3e4;border-radius:22px;overflow:hidden;font-family:Arial,Helvetica,sans-serif;color:#5b3a29">
<tr><td bgcolor="#5b3a29" align="center" style="background:#5b3a29;padding:20px 16px"><div style="font-family:'Courier New',monospace;font-size:11px;letter-spacing:.22em;color:#e0a62e">MORDUS DE MÉDECINE</div><div style="font-family:Georgia,serif;font-size:25px;font-weight:bold;color:#fff7e8;padding-top:6px">Nouveau sur le blog ☕</div></td></tr>
<tr><td style="padding:18px 14px 0"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#ffffff" style="background:#ffffff;border:2px solid #5b3a29;border-radius:16px;border-bottom:6px solid #c2603a">${img}
<tr><td style="padding:18px 18px 4px;font-family:Georgia,serif;font-size:21px;line-height:1.25;font-weight:bold">${esc(a.title)}</td></tr>
<tr><td style="padding:6px 18px;font-size:15px;line-height:1.55;color:#5d4636">${esc(a.desc)}</td></tr>
<tr><td align="center" style="padding:12px 18px 20px"><a href="${a.url}" style="display:inline-block;background:#c2603a;color:#ffffff;font-weight:bold;font-size:16px;text-decoration:none;padding:12px 26px;border-radius:999px;border-bottom:4px solid #e0a62e">Lire l'article</a></td></tr></table></td></tr>
<tr><td align="center" style="padding:20px;font-size:12px;line-height:1.7;color:#8a6a4b">La pause qu'il te faut !<br>Mordus de Médecine · redaction@mordus2med.com<br>Tu reçois ce message parce que tu t'es abonné(e) à l'infolettre du blog.<br><a href="${unsub}" style="color:#8a6a4b">Se désabonner</a></td></tr></table></td></tr></table></body></html>`;
}

Deno.serve(async () => {
  try {
    // 1. repérer les nouveaux articles dans le sitemap
    const map = await (await fetch(`${SITE}/sitemap.xml`, { cache: "no-store" })).text();
    const urls = [...map.matchAll(/<loc>(https:\/\/mordus2med\.com\/blog\/([a-z0-9-]+)\/)<\/loc>/g)];
    const known = new Set((await rows("newsletter_articles?select=slug")).map((x: any) => x.slug));
    for (const [, url, slug] of urls) {
      if (slug === "infolettre" || known.has(slug)) continue;
      await db("newsletter_articles", { method: "POST", headers: { Prefer: "resolution=ignore-duplicates" }, body: JSON.stringify({ slug, url }) });
    }
    // 2. envoyer ce qui reste à envoyer
    let sent = 0;
    for (const a of await rows("newsletter_articles?select=slug,url,first_seen&skip=eq.false&order=first_seen")) {
      const done = new Set((await rows(`newsletter_sends?select=subscriber_id&slug=eq.${a.slug}`)).map((x: any) => x.subscriber_id));
      const subs = (await rows(`newsletter_subscribers?select=id,email,token&status=eq.confirmed&confirmed_at=lt.${encodeURIComponent(a.first_seen)}&order=confirmed_at`)).filter((s: any) => !done.has(s.id));
      if (!subs.length) continue;
      const page = await fetch(a.url, { cache: "no-store" });
      if (!page.ok) continue;
      const html = await page.text();
      const art = { title: meta(html, "og:title").replace(/\s*[|—–-]\s*Mordus.*$/, ""), desc: meta(html, "og:description"), image: meta(html, "og:image"), url: a.url };
      if (!art.title) continue;
      for (const s of subs) {
        if (sent >= MAX_PER_RUN) return Response.json({ ok: true, sent });
        // réserver l'envoi : la clé unique empêche tout doublon
        const claim = await db("newsletter_sends", { method: "POST", body: JSON.stringify({ slug: a.slug, subscriber_id: s.id }) });
        if (!claim.ok) continue;
        const unsub = `${SITE}/blog/infolettre/?u=${s.token}`;
        const r = await fetch("https://api.brevo.com/v3/smtp/email", { method: "POST", headers: { "api-key": BREVO, "Content-Type": "application/json" }, body: JSON.stringify({ sender: { id: 2 }, to: [{ email: s.email }], subject: `${art.title} ☕`, htmlContent: mail(art, unsub), tags: ["newsletter-article"] }) });
        if (!r.ok) { console.log("brevo", r.status); await db(`newsletter_sends?slug=eq.${a.slug}&subscriber_id=eq.${s.id}`, { method: "DELETE" }); return Response.json({ ok: false, sent }, { status: 502 }); }
        sent++;
      }
    }
    return Response.json({ ok: true, sent });
  } catch (e) {
    console.log("newsletter-article", String(e));
    return Response.json({ ok: false }, { status: 500 });
  }
});
