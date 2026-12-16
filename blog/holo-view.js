/* Page du blog (widget Holo) :
   1) en lecture d'un article (?post=...), on masque la liste, « Au programme » et les boutons ; l'illustration est conservée ;
   2) on peut imposer une meta description à un article précis (liste DESC ci-dessous). */
(function () {
  // Meta descriptions imposées. Une règle s'applique si l'identifiant (?post=…) OU le titre de l'article correspond.
  var DESC = [
    { slug: /m[eè]mes?/i, titre: /m[eè]mes/i,
      texte: "Une sélection de mèmes et d'anecdotes de garde pour souffler entre deux consultations, sans attendre le burn-out." }
  ];
  function regle() {
    try {
      var p = new URLSearchParams(location.search).get('post'); if (!p) return null;
      var h = document.querySelector('.holo-blog-content h1, .holo-blog-content h2');
      var t = h ? h.textContent : document.title;
      for (var i = 0; i < DESC.length; i++) if ((DESC[i].slug && DESC[i].slug.test(p)) || (DESC[i].titre && DESC[i].titre.test(t))) return DESC[i];
    } catch (e) {}
    return null;
  }
  function metaDesc(txt) {
    var m = document.querySelector('meta[name="description"]');
    if (!m) { m = document.createElement('meta'); m.name = 'description'; document.head.appendChild(m); }
    if (m.getAttribute('content') !== txt) m.setAttribute('content', txt);
    var j = document.getElementById('holo-blog-jsonld');
    if (j) { try { var o = JSON.parse(j.textContent); if (o && o.description !== txt) { o.description = txt; j.textContent = JSON.stringify(o); } } catch (e) {} }
  }
  function maj() {
    try {
      var art = /[?&]post=/.test(location.search);
      document.body.classList.toggle('holo-article', art);
      var r = art ? regle() : null; if (r) metaDesc(r.texte);
    } catch (e) {}
  }
  maj(); window.addEventListener('popstate', maj); setInterval(maj, 400);
})();

/* Tri chronologique unique : les articles du site (.post) et ceux de Holo (.holo-blog-card) sont fusionnés dans une seule liste.
   ORDRE = -1 : du plus récent au plus ancien ; mettre 1 pour du plus ancien au plus récent.
   Si une date Holo est illisible, sa carte garde sa position relative (elle reste en tête). */
(function () {
  var ORDRE = -1;
  var MOIS = { janvier:0, janv:0, jan:0, january:0, fevrier:1, fev:1, feb:1, february:1, mars:2, mar:2, march:2, avril:3, avr:3, apr:3, april:3, mai:4, may:4,
    juin:5, jun:5, june:5, juillet:6, juil:6, jul:6, july:6, aout:7, aou:7, aug:7, august:7, septembre:8, sept:8, sep:8, september:8,
    octobre:9, oct:9, october:9, novembre:10, nov:10, november:10, decembre:11, dec:11, december:11 };
  function norm(t) { return String(t).toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, ''); }
  function lireDate(c) {
    try {
      if (c.getAttribute('data-ts')) { var d0 = Date.parse(c.getAttribute('data-ts')); if (!isNaN(d0)) return d0; }
      var tm = c.querySelector('time[datetime]');
      if (tm) { var d1 = Date.parse(tm.getAttribute('datetime')); if (!isNaN(d1)) return d1; }
      var e = c.querySelector('.holo-blog-card-date'); var t = norm(e ? e.textContent : '');
      var m = t.match(/(\d{4})-(\d{2})-(\d{2})/); if (m) return Date.UTC(+m[1], +m[2] - 1, +m[3], 12);
      m = t.match(/(\d{1,2})\s*[\/.]\s*(\d{1,2})\s*[\/.]\s*(\d{4})/); if (m) return Date.UTC(+m[3], +m[2] - 1, +m[1], 12);
      m = t.match(/(\d{1,2})(?:er)?\s+([a-z]+)\.?,?\s+(\d{4})/); if (m && MOIS[m[2]] != null) return Date.UTC(+m[3], MOIS[m[2]], +m[1], 12);
      m = t.match(/([a-z]+)\.?\s+(\d{1,2}),?\s+(\d{4})/); if (m && MOIS[m[1]] != null) return Date.UTC(+m[3], MOIS[m[1]], +m[2], 12);
    } catch (e) {}
    return null;
  }
  var miens = null;
  function trier() {
    try {
      var hb = document.getElementById('holo-blog'); if (!hb) return;
      var premiere = hb.querySelector('[class*="holo-blog-card"]:not([class*="holo-blog-card-"])') || hb.querySelector('[class*="holo-blog-card"]');
      if (!premiere) return;
      /* conteneur = parent de la première carte ; on remonte si les cartes sont dans des enveloppes */
      var liste = premiere.parentNode;
      while (liste && liste !== hb && liste.children.length < 2 && liste.parentNode) liste = liste.parentNode;
      if (!liste) return;
      if (!miens) miens = [].slice.call(document.querySelectorAll('.posts > a.post'));
      var enfants = [].slice.call(liste.children).filter(function (n) { return miens.indexOf(n) < 0 && n.nodeType === 1 && lireDate(n) !== undefined; });
      var tous = enfants.concat(miens);
      var items = tous.map(function (n, i) { return { n: n, i: i, d: lireDate(n) }; });
      var inconnus = items.filter(function (x) { return x.d == null; }), connus = items.filter(function (x) { return x.d != null; });
      connus.sort(function (a, b) { return (a.d - b.d) * ORDRE || a.i - b.i; });
      var final = inconnus.concat(connus).map(function (x) { return x.n; });
      var actuel = [].slice.call(liste.children);
      var pareil = actuel.length === final.length && final.every(function (n, i) { return actuel[i] === n; });
      if (!pareil) final.forEach(function (n) { liste.appendChild(n); });
    } catch (e) {}
  }
  document.addEventListener('DOMContentLoaded', trier); setInterval(trier, 500);
})();
