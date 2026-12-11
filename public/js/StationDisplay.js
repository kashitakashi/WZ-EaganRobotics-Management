// Polls /api/arena/station/:pos and draws the team number for one station.
// Plain JS, no libraries. Add ?demo=2220 to the URL to preview the layout
// without a field connection.
(() => {
  'use strict';

  const POLL_MS = 500;        // how often to ask the server
  const TIMEOUT_MS = 2000;    // give up on a single request after this long
  const FAILS_BEFORE_BANNER = 2;

  const station = document.body.dataset.station;
  const sign = document.getElementById('sign');
  const numberEl = document.getElementById('teamNumber');
  const linkText = document.getElementById('linkText');
  const stateEl = document.getElementById('matchState');
  const offlineEl = document.getElementById('offline');

  const demoTeam = new URLSearchParams(location.search).get('demo');

  let shownTeam = null;
  let failures = 0;

  function describeLink(d) {
    if (!d.fmsConnected) return { kind: 'wait', text: 'Waiting for the field system' };
    if (!d.team)         return { kind: 'wait', text: 'No team assigned' };
    if (d.bypassed)      return { kind: 'bypass', text: 'Station bypassed' };
    if (d.robotLinked)   return { kind: 'ready', text: 'Robot connected' };
    return { kind: 'wait', text: 'Waiting for robot' };
  }

  function showTeam(team) {
    const text = team ? String(team) : '\u2014';
    if (text === shownTeam) return;
    shownTeam = text;
    numberEl.textContent = text;
    sign.style.setProperty('--digits', Math.max(text.length, 3));
    // Replay the short entrance so a new team assignment is noticeable
    numberEl.classList.remove('settle');
    void numberEl.offsetWidth;
    numberEl.classList.add('settle');
  }

  function render(d) {
    showTeam(d.team);
    const link = describeLink(d);
    sign.dataset.link = link.kind;
    linkText.textContent = link.text;
    stateEl.textContent = d.stateName;
  }

  function setOffline(isOffline) {
    offlineEl.hidden = !isOffline;
    sign.classList.toggle('is-offline', isOffline);
  }

  async function fetchStation() {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
    try {
      const res = await fetch('/api/arena/station/' + encodeURIComponent(station), {
        cache: 'no-store',
        signal: controller.signal,
      });
      if (!res.ok) throw new Error('HTTP ' + res.status);
      return await res.json();
    } finally {
      clearTimeout(timer);
    }
  }

  async function tick() {
    try {
      render(await fetchStation());
      failures = 0;
      setOffline(false);
    } catch (err) {
      failures += 1;
      if (failures >= FAILS_BEFORE_BANNER) setOffline(true);
      console.error('Station update failed:', err);
    } finally {
      setTimeout(tick, POLL_MS);
    }
  }

  if (demoTeam) {
    render({
      team: Number(demoTeam) || 0,
      fmsConnected: true,
      robotLinked: true,
      bypassed: false,
      stateName: 'Pre-match',
    });
  } else {
    tick();
  }
})();
