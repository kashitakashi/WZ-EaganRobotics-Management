// Modules page (/system/modules): turn modules on or off for the next start, then restart.
// Talks only to this server's /api/system routes.
(function () {
    'use strict';

    function el(id) { return document.getElementById(id); }
    var msgEl = el('modMsg');
    var listEl = el('modList');
    var busy = false;

    function say(text, isError) {
        msgEl.textContent = text;
        msgEl.className = 'sys-msg' + (text ? (isError ? ' error' : ' ok') : '');
    }

    function api(method, url, body) {
        var opts = { method: method, headers: {} };
        if (body !== undefined) {
            opts.headers['Content-Type'] = 'application/json';
            opts.body = JSON.stringify(body);
        }
        return fetch(url, opts).then(function (res) {
            return res.json().catch(function () { return { success: false, error: 'HTTP ' + res.status }; });
        }).catch(function (err) {
            return { success: false, offline: true, error: 'Server did not answer: ' + err.message };
        });
    }

    function setBusy(on) {
        busy = on;
        Array.prototype.forEach.call(document.querySelectorAll('#mainview button, #mainview input'), function (b) {
            if (b.closest('dialog')) { return; }
            b.disabled = on || b.hasAttribute('data-locked');
        });
    }

    function node(tag, cls, text) {
        var n = document.createElement(tag);
        if (cls) { n.className = cls; }
        if (text !== undefined) { n.textContent = text; }
        return n;
    }

    function row(m) {
        var tr = document.createElement('tr');

        tr.appendChild(node('td', 'mod-name', m.name));
        tr.appendChild(node('td', 'mod-desc', m.description || ''));

        var now = node('td');
        now.appendChild(node('span', 'mod-state ' + (m.loaded ? 'on' : 'off'), m.loaded ? 'Loaded' : 'Off'));
        if (m.enabled !== m.loaded) {
            now.appendChild(node('span', 'mod-pending', m.enabled ? 'Loads after restart' : 'Unloads after restart'));
        }
        tr.appendChild(now);

        var cell = node('td');
        var lab = node('label', 'mod-switch' + (m.locked ? ' locked' : ''));
        var box = document.createElement('input');
        box.type = 'checkbox';
        box.checked = !!m.enabled;
        box.setAttribute('aria-label', 'Load ' + m.name + ' at next start');
        if (m.locked) {
            box.disabled = true;
            box.setAttribute('data-locked', '');
            lab.title = m.name + ' runs this page and cannot be turned off here';
        }
        box.addEventListener('change', function () { setModule(m.name, box.checked, box); });
        lab.appendChild(box);
        lab.appendChild(node('span', 'track'));
        lab.appendChild(node('span', 'mod-switch-text', m.locked ? 'Always on' : (m.enabled ? 'On' : 'Off')));
        cell.appendChild(lab);
        tr.appendChild(cell);
        return tr;
    }

    function render(r) {
        listEl.innerHTML = '';
        if (!r.success) {
            var tr = document.createElement('tr');
            var td = node('td', 'note', r.error || 'Could not load the module list');
            td.colSpan = 4;
            tr.appendChild(td);
            listEl.appendChild(tr);
            return;
        }
        (r.modules || []).forEach(function (m) { listEl.appendChild(row(m)); });
        var pending = (r.modules || []).filter(function (m) { return m.enabled !== m.loaded; });
        el('modRestartCard').hidden = pending.length === 0;
        el('modRestartText').textContent = pending.length === 1
            ? 'Restart the server to apply the change to ' + pending[0].name + '.'
            : 'Restart the server to apply ' + pending.length + ' module changes.';
    }

    function refresh() {
        return api('GET', '/api/system/modules').then(render);
    }

    function setModule(name, enabled, box) {
        if (busy) { return; }
        setBusy(true);
        api('POST', '/api/system/modules', { confirm: 'modules', name: name, enabled: enabled }).then(function (r) {
            setBusy(false);
            if (!r.success) {
                box.checked = !enabled;
                say(r.error || 'Could not save the change', true);
                return;
            }
            say(name + ' will be ' + (enabled ? 'on' : 'off') + ' after the next restart.' +
                (r.restartNeeded ? '' : ' It already is, so no restart is needed.'), false);
            refresh();
        });
    }

    // Back up once the module list answers and every module matches its switch. A reload in
    // place keeps the same process id, so the list is the reliable sign for both restart modes.
    function waitForServer() {
        var started = Date.now();
        function poll() {
            api('GET', '/api/system/modules').then(function (r) {
                if (r.success && !r.restartNeeded) {
                    say('Server is back up with the new module settings', false);
                    setBusy(false);
                    render(r);
                } else if (Date.now() - started > 90000) {
                    say('The server has not come back after 90 s. Check the server console.', true);
                    setBusy(false);
                    if (r.success) { render(r); }
                } else {
                    setTimeout(poll, 1500);
                }
            });
        }
        setTimeout(poll, 1500);
    }

    el('modRefresh').addEventListener('click', function () { say('', false); refresh(); });

    el('modRestart').addEventListener('click', function () {
        var dlg = el('modConfirm');
        dlg.addEventListener('close', function onClose() {
            dlg.removeEventListener('close', onClose);
            if (dlg.returnValue !== 'ok') { return; }
            setBusy(true);
            api('POST', '/api/system/restart', { confirm: 'restart' }).then(function (r) {
                if (!r.success && !r.offline) {
                    say(r.error || 'Restart failed', true);
                    setBusy(false);
                    return;
                }
                say((r.message || 'Restarting') + '...', false);
                waitForServer();
            });
        });
        dlg.returnValue = 'cancel';
        dlg.showModal();
        el('modConfirmOk').focus();
    });

    refresh();
})();
