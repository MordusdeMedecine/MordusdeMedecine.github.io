/* Page du blog : quand un article du widget est ouvert (?post=...), on masque ta liste d articles, le bloc Au programme et les boutons ; l illustration est conservée. */
(function () {
  function maj() { try { document.body.classList.toggle('holo-article', /[?&]post=/.test(location.search)); } catch (e) {} }
  maj(); window.addEventListener('popstate', maj); setInterval(maj, 400);
})();
