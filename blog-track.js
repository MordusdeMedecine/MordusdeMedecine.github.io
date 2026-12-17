/* Mesure d'audience interne (anonyme) pour le blog : visites, clics, temps, lecture jusqu'au bout.
   Même visiteur et même session que le site principal (mm_visitor / mm_sid). */
(function () {
  if (/[?&]vit=1/.test(location.search)) return; /* chargement caché par la vitrine de l'accueil : ne rien mesurer */
  var URL = 'https://qjrdhdwazoteemhgpclb.supabase.co/rest/v1/rpc/', KEY = 'sb_publishable_6ShoQb2xn_yOlvwsU-gmVw__YzvbYOV';
  var UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
  function uid() { return (window.crypto && crypto.randomUUID) ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx'.replace(/x/g, function () { return Math.floor(Math.random() * 16).toString(16); }); }
  function get(s, k) { try { return s.getItem(k); } catch (e) { return null; } }
  function set(s, k, v) { try { s.setItem(k, v); } catch (e) {} }
  var vis = get(localStorage, 'mm_visitor'); if (!UUID.test(vis || '')) { vis = uid(); set(localStorage, 'mm_visitor', vis); }
  var sid = get(sessionStorage, 'mm_sid'); if (!sid) { sid = uid(); set(sessionStorage, 'mm_sid', sid); }
  var parts = location.pathname.split('/').filter(Boolean), slug = parts[0] === 'blog' && parts[1] ? parts[1] : 'liste';
  var active = parseInt(get(sessionStorage, 'mm_act') || '0', 10) || 0, start = active;
  // Si le visiteur est connecté (ex. l'admin), on joint son jeton : l'audience le reconnaît par son nom.
  function token() { try { var j = JSON.parse(get(localStorage, 'sb-qjrdhdwazoteemhgpclb-auth-token') || 'null'); return j && j.access_token && (j.expires_at || 0) * 1000 > Date.now() ? j.access_token : ''; } catch (e) { return ''; } }
  function rpc(fn, body) {
    try { var h = { apikey: KEY, 'Content-Type': 'application/json' }, t = token(); if (t) h.Authorization = 'Bearer ' + t;
      fetch(URL + fn, { method: 'POST', keepalive: true, headers: h, body: JSON.stringify(body) }).catch(function () {}); } catch (e) {}
  }
  function ev(type, label) { rpc('track_event', { p_session: sid, p_visitor: vis, p_type: type, p_label: String(label || '').slice(0, 120) }); }
  function ping() { set(sessionStorage, 'mm_act', String(active)); rpc('track_ping', { p_session: sid, p_active: active }); }
  var ua = navigator.userAgent || '', touch = (navigator.maxTouchPoints || 0) > 1, ipad = /iPad/.test(ua) || (/Macintosh/.test(ua) && touch);
  var device = (ipad || (/Android/.test(ua) && !/Mobile/.test(ua)) || /Tablet/.test(ua)) ? 'Tablette' : (/Mobi|iPhone|Android/.test(ua) ? 'Mobile' : 'Ordinateur');
  var os = 'Autre'; if (/iPhone|iPad|iPod/.test(ua) || ipad) os = 'iOS'; else if (/Android/.test(ua)) os = 'Android'; else if (/Windows/.test(ua)) os = 'Windows'; else if (/Mac OS X/.test(ua)) os = 'macOS'; else if (/CrOS/.test(ua)) os = 'ChromeOS'; else if (/Linux/.test(ua)) os = 'Linux';
  var br = 'Autre'; if (/Edg\//.test(ua)) br = 'Edge'; else if (/OPR\/|Opera/.test(ua)) br = 'Opera'; else if (/SamsungBrowser/.test(ua)) br = 'Samsung Internet'; else if (/Firefox\/|FxiOS/.test(ua)) br = 'Firefox'; else if (/Chrome\/|CriOS/.test(ua)) br = 'Chrome'; else if (/Safari\//.test(ua)) br = 'Safari';
  var tz = ''; try { tz = Intl.DateTimeFormat().resolvedOptions().timeZone || ''; } catch (e) {}
  var ref = ''; try { if (document.referrer) { var h = new URL(document.referrer).hostname; if (h && h !== location.hostname) ref = h; } } catch (e) {}
  rpc('track_session', { p_session: sid, p_visitor: vis, p_device: device, p_os: os, p_browser: br, p_screen: (screen.width || 0) + 'x' + (screen.height || 0), p_lang: (navigator.language || '').slice(0, 20), p_tz: tz, p_referrer: ref });
  setTimeout(function () { ev('blog_visite', slug); }, 300);
  // Indicateur « robot probable » (même règle que le site principal)
  try {
    if (navigator.webdriver) ev('robot_probable', 'navigateur automatisé');
    else if (/bot|crawl|spider|slurp|headless|lighthouse|phantom|puppeteer|playwright|python|curl|wget|facebookexternalhit|preview/i.test(ua)) ev('robot_probable', 'agent : ' + ua.slice(0, 60));
    var geste = false, signale = false;
    ['pointerdown', 'touchstart', 'keydown', 'scroll', 'wheel', 'mousemove'].forEach(function (n) { window.addEventListener(n, function () { geste = true; }, { passive: true, capture: true, once: true }); });
    setInterval(function () { if (!signale && !geste && active - start >= 120) { signale = true; ev('robot_probable', 'aucun geste après 2 min'); } }, 5000);
  } catch (e) {}
  setInterval(function () { if (document.visibilityState === 'visible') active += 1; }, 1000);
  setInterval(function () { if (document.visibilityState === 'visible') ping(); }, 20000);
  var sent = false;
  function bye() {
    if (sent) return; sent = true;
    var s = active - start, b = s < 10 ? 'moins de 10 s' : s < 30 ? '10-30 s' : s < 120 ? '30 s-2 min' : s < 300 ? '2-5 min' : 'plus de 5 min';
    if (slug !== 'liste' || s >= 10) ev('blog_temps', slug + ' · ' + b);
    ping();
  }
  document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'hidden') { ping(); } });
  window.addEventListener('pagehide', bye);
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null; if (!a) return;
    var href = a.getAttribute('href') || '', t;
    try { var u = new URL(a.href, location.href); t = u.hostname === location.hostname ? (u.pathname + u.hash) : u.hostname; } catch (x) { t = href; }
    var tp = /tab=garde/.test(href) ? 'blog_mur' : /[?&]cas\b/.test(href) ? 'blog_cas' : 'blog_clic';
    ev(tp, slug + (tp === 'blog_clic' ? ' → ' + t : ''));
  }, true);
  var shareBtn = document.getElementById('sh'); if (shareBtn) shareBtn.addEventListener('click', function () { ev('blog_partage', slug); });
  var fin = false;
  window.addEventListener('scroll', function () {
    if (fin || slug === 'liste') return;
    var d = document.documentElement; if ((window.scrollY + window.innerHeight) / Math.max(d.scrollHeight, 1) > 0.9) { fin = true; ev('blog_fin', slug); }
  }, { passive: true });
})();
