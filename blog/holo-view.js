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
