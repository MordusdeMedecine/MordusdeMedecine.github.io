(function () {
  'use strict';
  var API = 'https://qjrdhdwazoteemhgpclb.supabase.co/functions/v1/newsletter';
  var KEY = 'sb_publishable_6ShoQb2xn_yOlvwsU-gmVw__YzvbYOV';
  function call(body) {
    return fetch(API, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: KEY }, body: JSON.stringify(body) })
      .then(function (r) { return r.json().catch(function () { return { ok: false }; }); });
  }
  var f = document.getElementById('nl-form');
  if (f) {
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
          if (r && r.ok) { f.style.display = 'none'; ok.hidden = false; document.getElementById('nl-fine').style.display = 'none'; }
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
        if (r && r.ok) set(c ? '🎉' : '👋', c ? 'Abonnement confirmé !' : 'Tu es désabonné(e)', c ? 'Tu recevras les nouveaux articles du blog directement dans ta boîte mail.' : "Tu ne recevras plus l'infolettre. Tu peux te réabonner quand tu veux depuis le blog.");
        else set('😕', 'Lien invalide ou expiré', "Retourne sur le blog et refais la demande d'abonnement.");
      }).catch(function () { set('😕', 'Connexion impossible', 'Réessaie dans un instant.'); });
    } else set('😕', 'Lien incomplet', "Ouvre le lien reçu par e-mail.");
  }
})();
