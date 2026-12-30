(function () {
  'use strict';
  var API = 'https://qjrdhdwazoteemhgpclb.supabase.co/functions/v1/newsletter';
  var KEY = 'sb_publishable_6ShoQb2xn_yOlvwsU-gmVw__YzvbYOV';
  function call(body) {
    return fetch(API, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: KEY }, body: JSON.stringify(body) })
      .then(function (r) { return r.json().catch(function () { return { ok: false }; }); });
  }
  // Étiquette « cadeau » au-dessus de chaque formulaire d'inscription, et lien vers le kit après confirmation
  var KIT = 'https://mordus2med.com/kit-de-survie/?src=confirmation';
  (function () {
    var css = '.nl-kit{position:relative;display:flex;align-items:center;gap:12px;margin-top:16px;background:linear-gradient(135deg,#fdf4ff,#fff7ed);border:2.5px dashed #c026d3;border-radius:16px;padding:14px 14px 12px 12px;box-shadow:4px 4px 0 #0b2a63;transform:rotate(-1.2deg);animation:nlkit 2.8s ease-in-out infinite}' +
      '.nl-kit .g{flex:none;font-size:2.3rem;line-height:1;animation:nlgift 1.4s ease-in-out infinite}' +
      '.nl-kit b{display:block;color:#c026d3;font:900 1.05rem/1.2 system-ui,-apple-system,sans-serif}' +
      '.nl-kit span.t{display:block;margin-top:3px;font-size:.9rem;line-height:1.4;color:#0b2a63}' +
      '.nl-kit .bdg{position:absolute;top:-13px;right:12px;background:#c026d3;color:#fff;font:900 .72rem system-ui,sans-serif;letter-spacing:.1em;padding:4px 11px;border-radius:999px;transform:rotate(5deg);box-shadow:2px 2px 0 #0b2a63}' +
      '.nl-kitgo{display:inline-block;margin-top:14px;background:#c026d3;color:#fff !important;text-decoration:none;font-weight:800;border-radius:999px;padding:13px 20px;box-shadow:3px 3px 0 #0b2a63}' +
      '@keyframes nlgift{0%,100%{transform:rotate(-10deg)}50%{transform:rotate(10deg) scale(1.15)}}' +
      '@keyframes nlkit{0%,100%{transform:rotate(-1.2deg)}50%{transform:rotate(-1.2deg) scale(1.025)}}' +
      '@media (prefers-reduced-motion:reduce){.nl-kit,.nl-kit .g{animation:none}}';
    var st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);
  })();
  var f = document.getElementById('nl-form');
  if (f) {
    var kit = document.createElement('div'); kit.className = 'nl-kit';
    kit.innerHTML = '<span class="bdg">OFFERT</span><span class="g" aria-hidden="true">🎁</span><span><b>Cadeau de bienvenue : ton Kit de survie de garde</b><span class="t">Bingo de garde, dictionnaire, tableau de survie, diplôme du survivant… Il t\'attend dès que tu confirmes ton inscription.</span></span>';
    f.parentNode.insertBefore(kit, f);
    var t0 = Date.now(), busy = false;
    var msg = document.getElementById('nl-msg'), ok = document.getElementById('nl-ok');
    f.addEventListener('submit', function (e) {
      e.preventDefault();
      if (busy) return;
      var email = (f.elements.email.value || '').trim();
      msg.textContent = '';
      if (!email) { msg.textContent = 'Écris ton adresse e-mail.'; return; }
      busy = true; f.querySelector('button').disabled = true;
      call({ action: 'subscribe', email: email, website: f.elements.website.value, t: Date.now() - t0 })
        .then(function (r) {
          if (r && r.ok) { f.style.display = 'none'; kit.style.display = 'none'; var os = ok.querySelector('span'); if (os) os.textContent = "Va dans ta boîte mail et clique sur « Confirmer mon abonnement » : ton Kit de survie de garde t'attend juste après. Pense à regarder dans les courriers indésirables."; ok.hidden = false; document.getElementById('nl-fine').style.display = 'none'; }
          else { msg.textContent = r && r.reason === 'email' ? "Cette adresse ne semble pas valide." : "Oups, l'inscription n'a pas fonctionné. Réessaie dans un instant."; busy = false; f.querySelector('button').disabled = false; }
        })
        .catch(function () { msg.textContent = "Connexion impossible. Réessaie dans un instant."; busy = false; f.querySelector('button').disabled = false; });
    });
  }
  var sh = document.getElementById('nl-share');
  if (sh) {
    sh.addEventListener('click', function () {
      var url = 'https://mordus2med.com/infolettre/', text = "Le bulletin de garde, l'infolettre du blog Mordus de Médecine : chaque nouvel article en premier, dans ta boîte mail.", m = document.getElementById('nl-share-msg');
      var done = function (t) { m.textContent = t; setTimeout(function () { m.textContent = ''; }, 3000); };
      if (navigator.share) { navigator.share({ title: 'Le bulletin de garde', text: text, url: url }).catch(function () {}); return; }
      var full = text + ' ' + url;
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(full).then(function () { done('Lien copié ✔'); }, function () { done(url); });
      else done(url);
    });
  }
  var box = document.getElementById('nl-result');
  if (box) {
    var q = new URLSearchParams(location.search), c = q.get('c'), u = q.get('u');
    var set = function (e, t, s) { box.querySelector('.e').textContent = e; box.querySelector('b').textContent = t; box.querySelector('span').textContent = s; box.className = 'ok' + (e === '😕' ? ' ko' : ''); };
    if (c || u) {
      call({ action: c ? 'confirm' : 'unsubscribe', token: c || u }).then(function (r) {
        if (r && r.ok && c) { var go = document.createElement('a'); go.className = 'nl-kitgo'; go.href = KIT; go.textContent = '🎁 Ouvrir mon Kit de survie de garde'; box.insertAdjacentElement('afterend', go); }
        if (r && r.ok) set(c ? '🎉' : '👋', c ? 'Abonnement confirmé !' : 'Tu es désabonné(e)', c ? 'Tu recevras les nouveaux articles du blog directement dans ta boîte mail. Et voici ton cadeau de bienvenue :' : "Tu ne recevras plus l'infolettre. Tu peux te réabonner quand tu veux depuis le blog.");
        else set('😕', 'Lien invalide ou expiré', "Retourne sur le blog et refais la demande d'abonnement.");
      }).catch(function () { set('😕', 'Connexion impossible', 'Réessaie dans un instant.'); });
    } else set('😕', 'Lien incomplet', "Ouvre le lien reçu par e-mail.");
  }
})();
