// Player Setup page (/setup): link each music slot to a Beefweb playlist.
// Talks to GET/POST /api/music/playlists (module/music/api/music-playlists.ps1).
(function () {
    const list = document.getElementById('plList');
    const msg = document.getElementById('plMsg');
    const saveBtn = document.getElementById('plSave');
    const refreshBtn = document.getElementById('plRefresh');

    const sourceText = {
        'linked': 'Picked here',
        'linked-by-title': 'Picked here (found again by name)',
        'name-match': 'Same name, not picked yet',
        'missing': 'Picked playlist is gone',
        'not-set': 'Nothing'
    };

    function say(text, isError) {
        msg.textContent = text || '';
        msg.classList.toggle('error', !!isError);
        msg.classList.toggle('ok', !!text && !isError);
    }

    function cell(text, cls) {
        const td = document.createElement('td');
        td.textContent = text;
        if (cls) td.className = cls;
        return td;
    }

    function render(data) {
        list.replaceChildren();
        if (!data.connected) say(data.error || 'Beefweb is not reachable.', true);
        for (const slot of data.slots) {
            const tr = document.createElement('tr');
            tr.appendChild(cell(slot.label, 'pl-slot'));

            const td = document.createElement('td');
            const sel = document.createElement('select');
            sel.dataset.slot = slot.key;
            sel.setAttribute('aria-label', 'Playlist for ' + slot.label);
            const none = document.createElement('option');
            none.value = '';
            none.textContent = '(not picked)';
            sel.appendChild(none);
            for (const pl of data.playlists) {
                const o = document.createElement('option');
                o.value = pl.id;
                o.textContent = pl.title + ' (' + pl.itemCount + (pl.itemCount === 1 ? ' song)' : ' songs)');
                sel.appendChild(o);
            }
            const picked = (slot.source === 'linked' || slot.source === 'linked-by-title') ? slot.id : '';
            sel.value = picked || '';
            sel.disabled = !data.connected;
            td.appendChild(sel);
            tr.appendChild(td);

            let now = sourceText[slot.source] || slot.source;
            if (slot.title) now = slot.title + ' · ' + now;
            else if (slot.source === 'missing' && slot.savedTitle) now = now + ' (' + slot.savedTitle + ')';
            tr.appendChild(cell(now, slot.id ? 'pl-now' : 'pl-now sys-warn'));
            list.appendChild(tr);
        }
        saveBtn.disabled = !data.connected;
    }

    async function load() {
        say('');
        try {
            const res = await fetch('/api/music/playlists', { headers: { 'Accept': 'application/json' } });
            render(await res.json());
        } catch (e) {
            say('Could not load playlists: ' + e, true);
        }
    }

    async function save() {
        const playlists = {};
        for (const sel of list.querySelectorAll('select[data-slot]')) playlists[sel.dataset.slot] = sel.value;
        saveBtn.disabled = true;
        try {
            const res = await fetch('/api/music/playlists', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
                body: JSON.stringify({ playlists: playlists })
            });
            const data = await res.json();
            if (!res.ok || !data.success) { say(data.error || ('Save failed (' + res.status + ')'), true); saveBtn.disabled = false; return; }
            render(data);
            say('Saved. The next song change uses these playlists.');
        } catch (e) {
            say('Save failed: ' + e, true);
            saveBtn.disabled = false;
        }
    }

    saveBtn.addEventListener('click', save);
    refreshBtn.addEventListener('click', load);
    load();
})();
