/* Encarts « Crée ton compte, c'est gratuit » sur chaque article du blog.
   Un bandeau sous le titre et une « ordonnance » en fin d'article. Masqués si le visiteur est déjà connecté.
   Le bouton ouvre l'accueil avec ?inscription=blog-<article>, qui ouvre directement le formulaire d'inscription. */
(function () {
  if (/[?&]vit=1/.test(location.search)) return;
  var art = document.querySelector('article'); if (!art) return;
  try { var j = JSON.parse(localStorage.getItem('sb-qjrdhdwazoteemhgpclb-auth-token') || 'null'); if (j && j.access_token) return; } catch (e) {}
  var parts = location.pathname.split('/').filter(Boolean), slug = parts[1] || 'blog';
  var href = 'https://mordus2med.com/?inscription=blog-' + encodeURIComponent(slug);
  var css = '' +
    '.ins-top{margin-top:14px;display:flex;align-items:center;gap:10px;flex-wrap:wrap;background:#fdf4ff;border:2px dashed #c026d3;border-radius:14px;padding:10px 12px;font-size:.92rem;line-height:1.4;color:#27304a}' +
    '.ins-top b{color:#0b2a63}.ins-top .t{flex:1 1 180px}' +
    '.ins-btn{display:inline-block;text-decoration:none;font-weight:800;border-radius:999px;padding:11px 18px;background:#c026d3;color:#fff !important;font-size:.92rem;white-space:nowrap;box-shadow:3px 3px 0 #0b2a63}' +
    '.ins-rx{position:relative;margin-top:30px;background:#fff;border:2px solid #0b2a63;border-radius:20px;padding:20px 18px 18px;box-shadow:6px 6px 0 #7c3aed;overflow:hidden}' +
    '.ins-rx .k{display:inline-block;background:#ede9fe;color:#6d28d9;font-weight:800;font-size:11px;letter-spacing:.14em;padding:6px 12px;border-radius:999px}' +
    '.ins-rx h2{margin-top:10px;font-size:1.3rem;font-weight:900;line-height:1.2;color:#0b2a63}.ins-rx h2 em{font-style:normal;color:#c026d3}' +
    '.ins-rx ul{list-style:none;padding:0;margin:12px 0 0;line-height:1.7;color:#27304a;font-size:.98rem}' +
    '.ins-rx .pos{margin-top:10px;font-size:.88rem;color:#8a7f66;font-style:italic}' +
    '.ins-rx .go{margin-top:14px}.ins-rx .ins-btn{font-size:1rem;padding:13px 22px}' +
    '.ins-rx .stamp{position:absolute;right:-6px;top:14px;transform:rotate(12deg);border:3px solid #c026d3;color:#c026d3;font-weight:900;font-size:.72rem;letter-spacing:.08em;padding:4px 8px;border-radius:8px;opacity:.85;background:#fff}';
  var st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);
  function track(where) {
    try {
      var KEY = 'sb_publishable_6ShoQb2xn_yOlvwsU-gmVw__YzvbYOV', sid = sessionStorage.getItem('mm_sid'), vis = localStorage.getItem('mm_visitor');
      if (!sid || !vis) return;
      fetch('https://qjrdhdwazoteemhgpclb.supabase.co/rest/v1/rpc/track_event', { method: 'POST', keepalive: true, headers: { apikey: KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_session: sid, p_visitor: vis, p_type: 'blog_inscription', p_label: (slug + ' · ' + where).slice(0, 120) }) }).catch(function () {});
    } catch (e) {}
  }
  function link(label, where) { var a = document.createElement('a'); a.className = 'ins-btn'; a.href = href; a.textContent = label; a.addEventListener('click', function () { track(where); }); return a; }
  // 1. Bandeau sous le titre
  var top = document.createElement('div'); top.className = 'ins-top';
  top.innerHTML = '<span class="t">🩺 <b>Pas encore Mordu ?</b> Ton compte se crée en une minute, et c\'est gratuit.</span>';
  top.appendChild(link("Je m'inscris", 'haut'));
  var meta = art.querySelector('.meta'); if (meta) meta.insertAdjacentElement('afterend', top);
  // 2. Ordonnance en fin d'article
  var rx = document.createElement('section'); rx.className = 'ins-rx'; rx.setAttribute('aria-label', 'Créer un compte');
  rx.innerHTML = '<span class="stamp">GRATUIT</span><span class="k">ORDONNANCE DU DR MORDUS</span>' +
    '<h2>Docteur, c\'est grave ? <em>Non : c\'est gratuit !</em></h2>' +
    '<ul><li>📝 Raconter tes anecdotes de garde sur le Mur</li><li>💬 Réagir et discuter dans la Salle de garde</li><li>🎲 Débloquer des jeux et des devinettes bonus</li><li>🔔 Être prévenu des nouveaux numéros</li></ul>' +
    '<p class="pos">Posologie : une minute, une seule fois. Aucun effet secondaire connu, à part des fous rires en garde.</p><div class="go"></div>';
  rx.querySelector('.go').appendChild(link('Créer mon compte gratuit', 'fin'));
  art.insertAdjacentElement('afterend', rx);
})();
