(function () {
  'use strict';
  var API = 'https://qjrdhdwazoteemhgpclb.supabase.co/rest/v1/rpc/';
  var KEY = 'sb_publishable_6ShoQb2xn_yOlvwsU-gmVw__YzvbYOV';
  var VAPID = 'BDAsHdicaCo6uWx0klPvMpfCB2QZEs-hu00On2ZX0bcIDFsyNohqYuBOS8gxdGY7wso9MxDPCqJfYnyMOyRDA3c';
  var box = document.getElementById('pu-box');
  if (!box) return;
  var btn = document.getElementById('pu-btn'), off = document.getElementById('pu-off'), msg = document.getElementById('pu-msg'), hint = document.getElementById('pu-hint');
  function rpc(name, body) {
    return fetch(API + name, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: KEY }, body: JSON.stringify(body) }).then(function (r) { if (!r.ok) throw new Error('rpc ' + r.status); return r.text(); });
  }
  function key(k) { var p = '='.repeat((4 - k.length % 4) % 4), r = atob((k + p).replace(/-/g, '+').replace(/_/g, '/')); return Uint8Array.from(r, function (c) { return c.charCodeAt(0); }); }
  var ios = /iPad|iPhone|iPod/.test(navigator.userAgent) && !window.navigator.standalone;
  var can = 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  function say(t) { msg.textContent = t || ''; }
  function view(sub) {
    btn.hidden = !!sub; off.hidden = !sub;
    hint.textContent = '';
  }
  if (!can) {
    btn.hidden = true;
    hint.textContent = ios ? "Sur iPhone : ouvre le menu Partager de Safari, choisis « Sur l'écran d'accueil », puis rouvre le site depuis l'icône pour activer les notifications." : "Ce navigateur ne gère pas les notifications. L'infolettre par e-mail reste disponible juste au-dessus.";
    return;
  }
  function getSub() { return navigator.serviceWorker.getRegistration('/').then(function (r) { return r && r.pushManager ? r.pushManager.getSubscription() : null; }).catch(function () { return null; }); }
  getSub().then(function (s) { view(s); });
  btn.addEventListener('click', function () {
    say(''); btn.disabled = true;
    if (Notification.permission === 'denied') { say('Les notifications sont bloquées pour ce site : autorise-les dans les réglages du navigateur.'); btn.disabled = false; return; }
    Notification.requestPermission().then(function (p) {
      if (p !== 'granted') { say('Notifications refusées.'); btn.disabled = false; return; }
      return navigator.serviceWorker.register('/sw.js', { scope: '/' }).then(function () { return navigator.serviceWorker.ready; }).then(function (reg) {
        return reg.pushManager.getSubscription().then(function (ex) { return ex || reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key(VAPID) }); });
      }).then(function (s) {
        var j = s.toJSON();
        // un appareil déjà abonné depuis le site garde ses choix (p_cats nul) ; sinon : uniquement « blog »
        return rpc('push_subscribe', { p_endpoint: j.endpoint, p_p256dh: j.keys.p256dh, p_auth: j.keys.auth, p_cats: ['blog'] }).then(function () { view(s); say(''); });
      });
    }).catch(function () { say("Impossible d'activer les notifications pour le moment. Réessaie dans un instant."); }).then(function () { btn.disabled = false; });
  });
  off.addEventListener('click', function () {
    getSub().then(function (s) { if (!s) { view(null); return; } return rpc('push_unsubscribe', { p_endpoint: s.endpoint }).catch(function () {}).then(function () { return s.unsubscribe(); }).then(function () { view(null); }); });
  });
})();
