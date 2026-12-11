// Page d'invitation : https://<domaine>/invite/<CODE> et /friend/<CODE>.
// Si l'app est installée, iOS ouvre directement l'app (Universal Link) et cette page n'est pas affichée.
(function () {
  'use strict';
  var cfg = window.DEBOUT_CONFIG || {};
  var INVITE_RE = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$/;
  var FRIEND_RE = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{8}$/;
  var MODES = { first_wins: 'First Wins — chacun sa mission', same_mission: 'Même mission pour tous', custom: 'Défi personnalisé' };
  var MISSIONS = { pushups: 'pompes', squats: 'squats', steps: 'pas', math: 'calculs', shake: 'secousses', memory: 'séquences à mémoriser',
                   bedPhoto: 'Faire son lit', objectPhoto: "Photo d'un objet", qrCode: 'Scanner un QR code', barcode: 'Scanner un code-barres' };
  var DAYS = ['', 'Dim', 'Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam'];
  var REASONS = {
    not_found: "Ce lien d'invitation n'existe pas. Vérifie qu'il a été copié en entier.",
    revoked: 'Ce lien a été désactivé par son créateur. Demande-lui un nouveau lien.',
    expired: 'Ce lien a expiré. Demande un nouveau lien à ton ami.',
    exhausted: "Ce lien a déjà été utilisé le nombre maximum de fois.",
    cancelled: 'Ce défi a été annulé.'
  };

  function $(id) { return document.getElementById(id); }
  function text(id, value) { $(id).textContent = value; }   // jamais innerHTML : pas d'injection possible

  function parsePath() {
    var parts = location.pathname.split('/').filter(Boolean);
    var kind = (parts[0] || '').toLowerCase();
    var raw = parts[1] || new URLSearchParams(location.search).get('code') || '';
    var code = raw.toUpperCase().replace(/[^A-Z0-9]/g, '');
    if ((kind === 'invite' || kind === 'i') && INVITE_RE.test(code)) return { kind: 'invite', code: code };
    if ((kind === 'friend' || kind === 'f') && FRIEND_RE.test(code)) return { kind: 'friend', code: code };
    return null;
  }

  function weekdays(list) {
    if (!list || list.length === 0) return 'une fois';
    if (list.length === 7) return 'tous les jours';
    var s = list.slice().sort().join(',');
    if (s === '2,3,4,5,6') return 'en semaine';
    if (s === '1,7') return 'le week-end';
    return list.map(function (d) { return DAYS[d] || ''; }).join(' ');
  }

  function pad(n) { return (n < 10 ? '0' : '') + n; }

  function missionText(m, mode) {
    if (mode === 'first_wins') return 'Mission : la tienne, au choix';
    if (!m || !m.kind) return 'Mission surprise';
    var label = MISSIONS[m.kind] || m.kind;
    if (['bedPhoto', 'objectPhoto', 'qrCode', 'barcode'].indexOf(m.kind) >= 0) return 'Mission : ' + label;
    return 'Mission : ' + (m.target || '') + ' ' + label;
  }

  function installURL() { return cfg.appStoreURL || cfg.testFlightURL || '#'; }

  function showActions(link) {
    $('actions').hidden = false;
    var appURL = 'debout://' + link.kind + '/' + link.code;
    $('open').href = appURL;
    var install = $('install');
    install.href = installURL();
    if (install.href.slice(-1) === '#') { install.hidden = true; }
    install.addEventListener('click', function () {
      // Après une installation depuis l'App Store, iOS ne transmet pas le lien à l'app :
      // on le copie (geste explicite de l'utilisateur) pour qu'il le colle dans Debout.
      try {
        if (navigator.clipboard) navigator.clipboard.writeText(location.origin + '/' + link.kind + '/' + link.code);
        $('copied').hidden = false;
      } catch (e) { /* copie impossible : les étapes restent affichées */ }
    });
  }

  function fail(message) {
    text('title', 'Invitation indisponible');
    $('error').hidden = false;
    text('error', message);
  }

  function rpc(fn, body) {
    if (!cfg.supabaseHost || !cfg.supabaseAnonKey) return Promise.reject(new Error('config'));
    return fetch('https://' + cfg.supabaseHost + '/rest/v1/rpc/' + fn, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseAnonKey, Authorization: 'Bearer ' + cfg.supabaseAnonKey },
      body: JSON.stringify(body)
    }).then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); });
  }

  var link = parsePath();
  if (!link) { fail("Ce lien n'est pas un lien d'invitation Debout valide."); return; }
  text('code', 'Code : ' + link.code.slice(0, link.kind === 'invite' ? 5 : 4) + '-' + link.code.slice(link.kind === 'invite' ? 5 : 4));

  if (link.kind === 'friend') {
    text('title', 'Un ami veut te défier au réveil');
    text('subtitle', 'Installe Debout puis ouvre ce lien pour devenir amis.');
    showActions(link);
    return;
  }

  rpc('get_invite_preview', { p_code: link.code }).then(function (p) {
    if (!p || !p.valid) { fail(REASONS[(p && p.reason) || 'not_found'] || "Cette invitation n'est plus valable."); return; }
    var c = p.competition || {};
    text('title', (p.inviter || 'Un ami') + ' te défie au réveil !');
    text('subtitle', 'Le premier sorti du lit gagne.');
    $('details').hidden = false;
    text('comp-title', c.title || 'Défi Debout');
    var tz = c.timezone ? ' (heure de ' + c.timezone.replace('_', ' ') + ')' : '';
    text('comp-time', pad(c.hour) + ':' + pad(c.minute) + ' · ' + weekdays(c.weekdays) + tz);
    text('comp-mode', MODES[c.mode] || c.mode || '');
    text('comp-mission', missionText(c.mission, c.mode));
    text('comp-players', (c.players || 0) + ' joueur' + (c.players > 1 ? 's' : '') + ' inscrit' + (c.players > 1 ? 's' : ''));
    if (p.expires_at) text('expires', 'Lien valable jusqu’au ' + new Date(p.expires_at).toLocaleString('fr-FR', { dateStyle: 'medium', timeStyle: 'short' }));
    showActions(link);
  }).catch(function () {
    // Serveur injoignable : l'invitation peut quand même être ouverte dans l'app.
    text('title', 'Tu es invité·e à un défi Debout');
    text('subtitle', "Impossible d'afficher les détails pour le moment, mais le lien reste utilisable dans l'app.");
    showActions(link);
  });
})();
