// Now playing bar on Music Control (/music). Polls GET /api/music/nowplaying
// (module/music/api/music-nowplaying.ps1) and moves the clock between polls.
(function () {
    const box = document.getElementById('nowPlaying');
    if (!box) return;
    const elState = document.getElementById('npState');
    const elSong = document.getElementById('npSong');
    const elPlaylist = document.getElementById('npPlaylist');
    const elTime = document.getElementById('npTime');
    const elFill = document.getElementById('npFill');
    const POLL_MS = 2000;
    let last = null;      // last response
    let lastAt = 0;       // when it arrived

    function fmt(sec) {
        if (!isFinite(sec) || sec < 0) sec = 0;
        sec = Math.floor(sec);
        return Math.floor(sec / 60) + ':' + String(sec % 60).padStart(2, '0');
    }

    function clean(v) { return (v && v !== '?') ? v : ''; }

    function drawTime() {
        if (!last || !last.connected || last.state === 'stopped' || !last.duration) {
            elTime.textContent = '\u00a0';
            elFill.style.width = '0';
            return;
        }
        let pos = last.position;
        if (last.state === 'playing') pos += (Date.now() - lastAt) / 1000;
        pos = Math.min(pos, last.duration);
        elTime.textContent = fmt(pos) + ' / ' + fmt(last.duration);
        elFill.style.width = (100 * pos / last.duration).toFixed(1) + '%';
    }

    function draw(d) {
        last = d; lastAt = Date.now();
        if (!d.connected) {
            box.dataset.state = 'offline';
            elState.textContent = 'Offline';
            elSong.textContent = 'foobar2000 is not reachable';
            elPlaylist.textContent = d.error || '';
            drawTime();
            return;
        }
        box.dataset.state = d.state || 'unknown';
        elState.textContent = d.state === 'playing' ? 'Playing' : d.state === 'paused' ? 'Paused' : 'Stopped';
        if (d.state === 'stopped' || !d.playlistTitle) {
            elSong.textContent = 'Nothing playing';
            elPlaylist.textContent = '\u00a0';
        } else {
            const title = clean(d.title) || 'Unknown song';
            const artist = clean(d.artist);
            elSong.textContent = artist ? title + ' \u2013 ' + artist : title;
            const slots = (d.slots || []).join(', ');
            elPlaylist.textContent = 'Playlist: ' + d.playlistTitle + (slots ? ' \u00b7 ' + slots : '');
        }
        drawTime();
    }

    async function poll() {
        try {
            const res = await fetch('/api/music/nowplaying', { headers: { 'Accept': 'application/json' }, cache: 'no-store' });
            draw(await res.json());
        } catch (e) {
            draw({ connected: false, error: 'Server not reachable' });
        }
    }

    poll();
    setInterval(poll, POLL_MS);
    setInterval(drawTime, 500);
})();
