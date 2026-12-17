/* Mesure d'audience Google Analytics : ne démarre qu'avec l'accord du visiteur (bandeau). */
(function () {
  if (/[?&]vit=1/.test(location.search)) return; /* chargement caché par la vitrine de l'accueil : ne rien mesurer */
  var ID = 'G-XSMWBWFPQ8', KEY = 'mm_ga';
  var PRIVATE = { admin: 1, dashboard: 1 };
  function get() { try { return localStorage.getItem(KEY); } catch (e) { return null; } }
  function set(v) { try { localStorage.setItem(KEY, v); } catch (e) {} }
  var started = false;
  function start() {
    if (started) return; started = true;
    window.dataLayer = window.dataLayer || [];
    window.gtag = function () { window.dataLayer.push(arguments); };
    gtag('js', new Date());
    gtag('config', ID, { send_page_view: true, anonymize_ip: true });
    var s = document.createElement('script'); s.async = true;
    s.src = 'https://www.googletagmanager.com/gtag/js?id=' + ID;
    document.head.appendChild(s);
    // le site principal change de section sans recharger la page : on les compte comme des pages vues
    var o = window.switchTab;
    if (typeof o === 'function' && !o.__ga) {
      var w = function (t) {
        var r = o.apply(this, arguments);
        try { if (!PRIVATE[t] && window.gtag) gtag('event', 'page_view', { page_title: 'Section : ' + t, page_location: location.origin + '/?tab=' + t }); } catch (e) {}
        return r;
      };
      w.__ga = 1; window.switchTab = w;
    }
  }
  function banner() {
    if (document.getElementById('mm-ga-bar')) return;
    var d = document.createElement('div'); d.id = 'mm-ga-bar'; d.setAttribute('role', 'dialog'); d.setAttribute('aria-label', 'Mesure d’audience');
    d.style.cssText = 'position:fixed;left:8px;right:8px;bottom:8px;z-index:100001;background:#1e1b4b;color:#fff;border:2px solid #facc15;border-radius:14px;padding:12px 14px;font:14px/1.45 system-ui,-apple-system,Segoe UI,Roboto,Arial,sans-serif;box-shadow:0 6px 24px rgba(0,0,0,.4);max-width:560px;margin:0 auto';
    var more = (typeof window.openLegal === 'function') ? ' <a href="#" id="mm-ga-more" style="color:#facc15;text-decoration:underline">En savoir plus</a>' : '';
    d.innerHTML = '<div>🍪 Pour améliorer le site, nous mesurons l’audience avec Google Analytics (pages lues, pays, type d’appareil). Acceptez-vous ?' + more + '</div>' +
      '<div style="display:flex;gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" id="mm-ga-yes" style="background:#facc15;color:#1e1b4b;font-weight:800;border:0;border-radius:999px;padding:9px 18px;cursor:pointer">Accepter</button>' +
      '<button type="button" id="mm-ga-no" style="background:transparent;color:#fff;font-weight:700;border:2px solid #fff;border-radius:999px;padding:7px 16px;cursor:pointer">Refuser</button></div>';
    document.body.appendChild(d);
    document.getElementById('mm-ga-yes').onclick = function () { set('yes'); d.remove(); start(); };
    document.getElementById('mm-ga-no').onclick = function () { set('no'); d.remove(); };
    var m = document.getElementById('mm-ga-more'); if (m) m.onclick = function (e) { e.preventDefault(); try { openLegal('confidentialite'); } catch (x) {} };
  }
  function init() {
    var v = get();
    if (v === 'yes') start(); else if (v !== 'no') setTimeout(banner, 2500);
  }
  if (document.readyState === 'complete') init(); else window.addEventListener('load', init);
})();
