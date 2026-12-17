// TEMPLATE scorekeeper page for module/GameTemplate (see module/GameTemplate/menu/scorekeeper.pode).
// Builds its buttons and score table from /api/game/config, so a new season only
// edits config/scoring.json. Game2026's hand built page is public/js/scorekeeper.js.
(function () {
  var cfg = null;

  function el(tag, attrs, text) {
    var e = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) { e.setAttribute(k, attrs[k]); });
    if (text !== undefined) e.textContent = text;
    return e;
  }

  // Every counter the scorekeeper can change: scoring elements, then the two fouls.
  function counters() {
    var list = cfg.scoring.elements.map(function (x) {
      return { id: x.id, label: x.label + ' (' + x.points + ')' };
    });
    list.push({ id: 'minorFoul', label: cfg.scoring.fouls.minor.label + ' committed' });
    list.push({ id: 'majorFoul', label: cfg.scoring.fouls.major.label + ' committed' });
    return list;
  }

  function send(alliance, element, delta) {
    return fetch('/api/game/scorekeeper', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ alliance: alliance, element: element, delta: delta })
    }).then(function () { refresh(); });
  }

  function buildSide(alliance, box) {
    var rows = box.querySelector('.gt-rows');
    counters().forEach(function (c) {
      var row = el('div', { class: 'gt-row' });
      var minus = el('button', { type: 'button', class: 'btn-ghost' }, '−');
      var plus = el('button', { type: 'button', class: alliance === 'red' ? 'btn-red' : 'btn-blue' }, '+');
      minus.onclick = function () { send(alliance, c.id, -1); };
      plus.onclick = function () { send(alliance, c.id, 1); };
      row.appendChild(minus);
      row.appendChild(el('span', {}, c.label));
      row.appendChild(el('strong', { id: 'gt-' + alliance + '-' + c.id }, '0'));
      row.appendChild(plus);
      rows.appendChild(row);
    });
  }

  function buildMatrix() {
    var t = document.getElementById('gtMatrix');
    var head = el('tr', { class: 'head' });
    head.appendChild(el('td', { class: 'red' }, 'RED'));
    head.appendChild(el('td', { class: 'PointLines' }, cfg.scoring.game || cfg.module));
    head.appendChild(el('td', { class: 'blue' }, 'BLUE'));
    t.appendChild(head);
    var lines = cfg.scoring.elements.map(function (x) { return { id: x.id, label: x.label }; });
    if (cfg.scoring.sensor && cfg.scoring.sensor.enabled) lines.push({ id: '_sensor', label: cfg.scoring.sensor.label });
    lines.push({ id: '_fouls', label: 'Foul points' });
    lines.push({ id: '_total', label: 'Total' });
    lines.forEach(function (l) {
      var tr = el('tr', l.id === '_total' ? { class: 'total' } : {});
      tr.appendChild(el('td', { class: 'red', id: 'gtm-red-' + l.id }, '0'));
      tr.appendChild(el('td', { class: 'PointLines' }, l.label));
      tr.appendChild(el('td', { class: 'blue', id: 'gtm-blue-' + l.id }, '0'));
      t.appendChild(tr);
    });
  }

  function setText(id, v) { var e = document.getElementById(id); if (e) e.textContent = v; }

  function refresh() {
    Promise.all([
      fetch('/api/game/scorekeeper').then(function (r) { return r.json(); }),
      fetch('/api/game/period').then(function (r) { return r.json(); })
    ]).then(function (res) {
      var data = res[0], period = res[1];
      setText('gtPeriod', period.period);
      ['red', 'blue'].forEach(function (a) {
        var p = data.points[a], s = data.score[a];
        Object.keys(p.elements).forEach(function (id) {
          setText('gt-' + a + '-' + id, p.elements[id]);
          setText('gtm-' + a + '-' + id, s.elements[id].points);
        });
        setText('gt-' + a + '-minorFoul', p.fouls.minor);
        setText('gt-' + a + '-majorFoul', p.fouls.major);
        setText('gtm-' + a + '-_sensor', s.sensor.total);
        setText('gtm-' + a + '-_fouls', s.foulPoints);
        setText('gtm-' + a + '-_total', s.total);
      });
    }).catch(function () { setText('gtPeriod', 'server unreachable'); });
  }

  fetch('/api/game/config').then(function (r) { return r.json(); }).then(function (c) {
    cfg = c;
    buildSide('red', document.getElementById('gtRed'));
    buildSide('blue', document.getElementById('gtBlue'));
    buildMatrix();
    document.getElementById('gtReset').onclick = function () {
      if (window.confirm('Zero every score for both alliances?')) {
        fetch('/api/game/reset', { method: 'POST' }).then(refresh);
      }
    };
    refresh();
    setInterval(refresh, 1000);
  });
})();
