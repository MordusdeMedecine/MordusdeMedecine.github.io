// Achat Google Play d'un numéro : on vérifie le jeton auprès de Google, puis on déverrouille.
// Secret requis : GOOGLE_PLAY_SA (fichier JSON du compte de service). Produits : numero_<id>.
const env = (k: string) => Deno.env.get(k) ?? "";
const SB = env("SUPABASE_URL"), KEY = env("SUPABASE_SERVICE_ROLE_KEY"), PKG = "com.mordus2med.app";
const H = { apikey: KEY, Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" };
const ORIGINS = ["https://mordus2med.com", "https://www.mordus2med.com"];
const cors = (req: Request) => { const o = req.headers.get("origin") || ""; return { "Access-Control-Allow-Origin": ORIGINS.includes(o) ? o : ORIGINS[0], "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }; };
const json = (req: Request, b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors(req), "Content-Type": "application/json" } });
const b64 = (u: Uint8Array) => btoa(String.fromCharCode(...u)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const enc = (o: unknown) => b64(new TextEncoder().encode(JSON.stringify(o)));

async function googleToken(): Promise<string> {
  const sa = JSON.parse(env("GOOGLE_PLAY_SA"));
  const now = Math.floor(Date.now() / 1000);
  const head = `${enc({ alg: "RS256", typ: "JWT" })}.${enc({ iss: sa.client_email, scope: "https://www.googleapis.com/auth/androidpublisher", aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 })}`;
  const der = Uint8Array.from(atob(sa.private_key.replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = b64(new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(head))));
  const r = await fetch("https://oauth2.googleapis.com/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${head}.${sig}` }) });
  const t = (await r.json().catch(() => ({}))).access_token;
  if (!t) throw new Error(`google auth ${r.status}`);
  return t;
}
const db = async (path: string, init: RequestInit = {}) => { const r = await fetch(`${SB}/rest/v1/${path}`, { ...init, headers: { ...H, ...(init.headers || {}) } }); if (!r.ok && r.status !== 409) throw new Error(`db ${r.status}`); return r; };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(req) });
  if (req.method !== "POST") return json(req, { ok: false }, 405);
  try {
    const u = await fetch(`${SB}/auth/v1/user`, { headers: { apikey: KEY, Authorization: req.headers.get("authorization") || "" } });
    const user = u.ok ? await u.json() : null;
    if (!user?.id) return json(req, { ok: false, reason: "login" }, 401);
    const b = await req.json().catch(() => ({}));
    const sku = String(b.sku || ""), token = String(b.token || "");
    const m = /^numero_(\d{1,6})$/.exec(sku);
    if (!m || token.length < 10 || token.length > 2000) return json(req, { ok: false, reason: "invalid" }, 400);
    const issue = Number(m[1]);
    const auth = { Authorization: `Bearer ${await googleToken()}` };
    const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PKG}/purchases/products/${sku}/tokens/${encodeURIComponent(token)}`;
    const g = await fetch(url, { headers: auth });
    if (!g.ok) return json(req, { ok: false, reason: "google" }, 400);
    const p = await g.json();
    if (p.purchaseState !== 0) return json(req, { ok: false, reason: "not_paid" }, 400);
    // un jeton ne sert qu'à un seul compte
    await db("play_purchases", { method: "POST", body: JSON.stringify({ token, user_id: user.id, issue_id: issue, order_id: p.orderId || null }) });
    const own = await (await db(`play_purchases?select=user_id,issue_id&token=eq.${encodeURIComponent(token)}`)).json();
    if (own[0]?.user_id !== user.id || own[0]?.issue_id !== issue) return json(req, { ok: false, reason: "used" }, 403);
    const have = await (await db(`unlocked_issues?select=issue_id&user_id=eq.${user.id}&issue_id=eq.${issue}`)).json();
    if (!have.length) await db("unlocked_issues", { method: "POST", body: JSON.stringify({ user_id: user.id, issue_id: issue }) });
    // sans accusé de réception sous 3 jours, Google rembourse l'acheteur
    if (p.acknowledgementState === 0) { const a = await fetch(`${url}:acknowledge`, { method: "POST", headers: auth }); if (!a.ok) return json(req, { ok: false, reason: "ack" }, 502); }
    return json(req, { ok: true, issue });
  } catch (e) {
    console.log(String(e));
    return json(req, { ok: false, reason: "server" }, 500);
  }
});
