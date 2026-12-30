// Server Config page (/system/config): view and edit data/server.json, then restart if needed.
// Talks only to this server's /api/system routes. Secrets arrive masked and stay masked.
(function () {
    'use strict';

    function el(id) { return document.getElementById(id); }
    var msgEl = el('cfgMsg');
    var jsonEl = el('cfgJson');
    var busy = false;
    var view = 'form';
    var info = null;        // last GET /api/system/config answer
    var cfg = {};           // the config being edited (secrets masked)
    var savedText = '';     // the config as loaded, to tell if there are unsaved changes
    var fieldKeys = [];
    var lastErrors = [];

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

    function node(tag, cls, text) {
        var n = document.createElement(tag);
        if (cls) { n.className = cls; }
        if (text !== undefined) { n.textContent = text; }
        return n;
    }

    function setBusy(on) {
        busy = on;
        Array.prototype.forEach.call(document.querySelectorAll('#mainview button, #mainview input, #mainview textarea'), function (b) {
            if (b.closest('dialog')) { return; }
            b.disabled = on;
        });
    }

    function pretty(o) { return JSON.stringify(o, null, 4); }

    // ---- editor state ---------------------------------------------------------------

    // The config text as it is now, from whichever view is showing.
    function currentText() { return view === 'json' ? jsonEl.value : pretty(cfg); }

    function updateDirty() {
        var dirty;
        try { dirty = pretty(JSON.parse(currentText())) !== savedText; } catch (e) { dirty = true; }
        el('cfgDirty').hidden = !dirty;
        return dirty;
    }

    function setValue(key, value) {
        cfg[key] = value;
        clearFieldError(key);
        updateDirty();
    }

    // ---- form view ------------------------------------------------------------------

    function badge(applies) {
        return node('span', 'cfg-applies ' + applies, applies === 'live' ? 'Applies now' : 'After restart');
    }

    function fieldRow(f) {
        var row = node('div', 'cfg-field');
        row.setAttribute('data-key', f.key);
        var head = node('div', 'cfg-field-head');
        var id = 'cfgf-' + f.key;
        var value = cfg[f.key];

        if (f.type === 'bool') {
            var lab = node('label', 'mod-switch');
            var box = document.createElement('input');
            box.type = 'checkbox';
            box.id = id;
            box.checked = value === true;
            var text = node('span', 'mod-switch-text', f.label);
            box.addEventListener('change', function () { setValue(f.key, box.checked); });
            lab.appendChild(box);
            lab.appendChild(node('span', 'track'));
            lab.appendChild(text);
            head.appendChild(lab);
            head.appendChild(badge(f.applies));
            row.appendChild(head);
        } else if (f.type === 'modules') {
            head.appendChild(node('span', 'cfg-label', f.label));
            head.appendChild(badge(f.applies));
            row.appendChild(head);
            var list = node('div', 'cfg-modules');
            var current = Array.isArray(value) ? value : [];
            (info.modules || []).forEach(function (m) {
                if (m === 'System') { return; }
                var l = node('label', 'check-row');
                var c = document.createElement('input');
                c.type = 'checkbox';
                c.checked = current.indexOf(m) !== -1;
                c.addEventListener('change', function () {
                    var now = Array.isArray(cfg[f.key]) ? cfg[f.key].slice() : [];
                    var i = now.indexOf(m);
                    if (c.checked && i === -1) { now.push(m); }
                    if (!c.checked && i !== -1) { now.splice(i, 1); }
                    setValue(f.key, now);
                });
                l.appendChild(c);
                l.appendChild(node('span', '', m));
                list.appendChild(l);
            });
            // Names in the file that are not module folders, so they are not lost silently.
            current.forEach(function (m) {
                if ((info.modules || []).indexOf(m) === -1) {
                    list.appendChild(node('span', 'cfg-unknown sys-warn', m + ' (no such module, remove it in the JSON view)'));
                }
            });
            row.appendChild(list);
        } else {
            var l2 = node('label', 'cfg-label', f.label);
            l2.htmlFor = id;
            head.appendChild(l2);
            head.appendChild(badge(f.applies));
            row.appendChild(head);
            var input = document.createElement('input');
            input.type = 'text';
            input.id = id;
            input.autocomplete = 'off';
            input.spellcheck = false;
            input.value = typeof value === 'string' ? value : (value === undefined || value === null ? '' : JSON.stringify(value));
            input.addEventListener('input', function () { setValue(f.key, input.value); });
            row.appendChild(input);
        }
        row.appendChild(node('p', 'note cfg-help', f.help || ''));
        row.appendChild(node('p', 'cfg-error', ''));
        return row;
    }

    function renderForm() {
        var box = el('cfgFields');
        box.innerHTML = '';
        (info.fields || []).forEach(function (f) { box.appendChild(fieldRow(f)); });

        var other = Object.keys(cfg).filter(function (k) { return fieldKeys.indexOf(k) === -1; });
        el('cfgOther').hidden = other.length === 0;
        var dl = el('cfgOtherList');
        dl.innerHTML = '';
        other.forEach(function (k) {
            dl.appendChild(node('dt', '', k));
            var v = cfg[k];
            dl.appendChild(node('dd', 'cfg-code', typeof v === 'string' ? v : JSON.stringify(v)));
        });
        showErrors(lastErrors);
    }

    // ---- errors and warnings --------------------------------------------------------

    function clearFieldError(key) {
        var row = document.querySelector('.cfg-field[data-key="' + key + '"]');
        if (row) { row.classList.remove('has-error'); row.querySelector('.cfg-error').textContent = ''; }
    }

    function showErrors(errors) {
        lastErrors = errors || [];
        Array.prototype.forEach.call(document.querySelectorAll('.cfg-field'), function (row) {
            row.classList.remove('has-error');
            row.querySelector('.cfg-error').textContent = '';
        });
        var loose = [];
        lastErrors.forEach(function (e) {
            var row = e.key ? document.querySelector('.cfg-field[data-key="' + e.key + '"]') : null;
            if (row) {
                row.classList.add('has-error');
                var p = row.querySelector('.cfg-error');
                p.textContent = (p.textContent ? p.textContent + ' ' : '') + e.message;
            } else {
                loose.push(e.message);
            }
        });
        // Errors that belong to no form field (bad JSON, other settings) show under the JSON box,
        // and switch to it so they can be seen.
        el('cfgJsonError').textContent = loose.join(' ');
        if (loose.length && view !== 'json') { showView('json'); }
    }

    function fillList(ul, items) {
        ul.innerHTML = '';
        (items || []).forEach(function (w) { ul.appendChild(node('li', 'sys-warn', w.message || w)); });
        ul.hidden = !items || items.length === 0;
    }

    // ---- views ----------------------------------------------------------------------

    function showView(which) {
        if (which === view) { return true; }
        if (which === 'form') {
            var parsed;
            try { parsed = JSON.parse(jsonEl.value); } catch (e) {
                el('cfgJsonError').textContent = 'Fix the JSON before going back to Settings: ' + e.message;
                return false;
            }
            if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
                el('cfgJsonError').textContent = 'The config must be one JSON object, starting with {';
                return false;
            }
            cfg = parsed;
            view = 'form';
            el('cfgJsonError').textContent = '';
            renderForm();
        } else {
            jsonEl.value = pretty(cfg);
            view = 'json';
        }
        el('cfgForm').hidden = view !== 'form';
        el('cfgJsonPane').hidden = view !== 'json';
        el('cfgTabForm').classList.toggle('active', view === 'form');
        el('cfgTabJson').classList.toggle('active', view === 'json');
        el('cfgTabForm').setAttribute('aria-selected', String(view === 'form'));
        el('cfgTabJson').setAttribute('aria-selected', String(view === 'json'));
        return true;
    }

    // Loads a config text into the editor (from the server or a backup).
    function loadText(text, keepSaved) {
        var parsed = null;
        try { parsed = JSON.parse(text); } catch (e) { parsed = null; }
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
            cfg = parsed;
            if (!keepSaved) { savedText = pretty(cfg); }
            if (view === 'json') { jsonEl.value = pretty(cfg); } else { renderForm(); }
        } else {
            // A file that does not parse can only be fixed as text.
            cfg = {};
            if (!keepSaved) { savedText = ''; }
            showView('json');
            jsonEl.value = text || '';
        }
        updateDirty();
    }

    function renderRestart(r) {
        var pending = r.pending || [];
        el('cfgRestartCard').hidden = pending.length === 0;
        el('cfgRestartText').textContent = 'Saved, but the server still runs with the old ' +
            (pending.length === 1 ? 'value of ' + pending[0] : 'values of ' + pending.join(', ')) +
            '. Restart the server to apply ' + (pending.length === 1 ? 'it.' : 'them.');
    }

    function renderBackups(list) {
        var tb = el('cfgBackupList');
        tb.innerHTML = '';
        if (!list || !list.length) {
            var tr0 = document.createElement('tr');
            var td0 = node('td', 'note', 'No backups yet. The first save makes one.');
            td0.colSpan = 3;
            tr0.appendChild(td0);
            tb.appendChild(tr0);
            return;
        }
        list.forEach(function (b) {
            var tr = document.createElement('tr');
            tr.appendChild(node('td', '', new Date(b.time).toLocaleString()));
            tr.appendChild(node('td', 'cfg-code', b.name));
            var td = node('td', 'cfg-backup-act');
            var btn = node('button', 'btn btn-ghost', 'Load');
            btn.type = 'button';
            btn.addEventListener('click', function () { loadBackup(b.name); });
            td.appendChild(btn);
            tr.appendChild(td);
            tb.appendChild(tr);
        });
    }

    function refresh() {
        return api('GET', '/api/system/config').then(function (r) {
            if (!r.success) { say(r.error || 'Could not load data/server.json', true); return; }
            info = r;
            fieldKeys = (r.fields || []).map(function (f) { return f.key; });
            el('cfgBroken').hidden = !r.broken;
            el('cfgBrokenText').textContent = r.error || '';
            el('cfgSecretNote').hidden = !(r.secrets && r.secrets.length);
            lastErrors = [];
            fillList(el('cfgWarnings'), []);
            loadText(r.text, false);
            renderRestart(r);
            renderBackups(r.backups);
        });
    }

    function loadBackup(name) {
        if (busy) { return; }
        api('GET', '/api/system/config/backup?name=' + encodeURIComponent(name)).then(function (r) {
            if (!r.success) { say(r.error || 'Could not load the backup', true); return; }
            lastErrors = [];
            loadText(r.text, true);
            say('Loaded ' + name + ' into the editor. Press Save to use it.', false);
        });
    }

    // ---- save -----------------------------------------------------------------------

    function describe(r) {
        var changed = r.changed || [];
        if (!changed.length) { return 'Nothing changed.'; }
        var live = (info.fields || []).filter(function (f) { return f.applies === 'live'; }).map(function (f) { return f.key; });
        var later = changed.filter(function (k) { return live.indexOf(k) === -1; });
        var now = changed.filter(function (k) { return live.indexOf(k) !== -1; });
        var parts = ['Changes: ' + changed.join(', ') + '.'];
        if (later.length) { parts.push(later.join(', ') + (later.length === 1 ? ' needs' : ' need') + ' a restart to take effect.'); }
        if (now.length) { parts.push(now.join(', ') + ' takes effect right away.'); }
        return parts.join(' ');
    }

    function save() {
        if (busy) { return; }
        var text = currentText();
        try { JSON.parse(text); } catch (e) {
            showErrors([{ key: '', message: 'Not valid JSON: ' + e.message }]);
            say('Not saved: the JSON is not valid', true);
            return;
        }
        setBusy(true);
        say('Checking...', false);
        // First a check only, so the dialog can say what changes and what needs a restart.
        api('POST', '/api/system/config', { confirm: 'config', text: text, check: true }).then(function (r) {
            setBusy(false);
            showErrors(r.errors || []);
            fillList(el('cfgWarnings'), r.warnings);
            if (!r.success) { say(r.error || 'Not saved', true); return; }
            if (!(r.changed || []).length) { say('Nothing changed, so nothing was saved.', false); return; }
            say('', false);
            el('cfgSaveSummary').textContent = describe(r);
            fillList(el('cfgSaveWarnings'), r.warnings);
            var dlg = el('cfgSaveConfirm');
            dlg.addEventListener('close', function onClose() {
                dlg.removeEventListener('close', onClose);
                if (dlg.returnValue !== 'ok') { return; }
                doSave(text);
            });
            dlg.returnValue = 'cancel';
            dlg.showModal();
            el('cfgSaveOk').focus();
        });
    }

    function doSave(text) {
        setBusy(true);
        api('POST', '/api/system/config', { confirm: 'config', text: text }).then(function (r) {
            setBusy(false);
            showErrors(r.errors || []);
            if (!r.success) { say(r.error || 'Not saved', true); return; }
            var restart = r.restartNeeded ? ' Restart the server to apply it.' : (r.saved ? ' It is already in effect.' : '');
            var backup = r.backup ? ' The old file is in data/config-backups/' + r.backup + '.' : '';
            refresh().then(function () {
                fillList(el('cfgWarnings'), r.warnings);
                say((r.message || 'Saved') + '.' + backup + restart, false);
            });
        });
    }

    // ---- restart (same as the Modules page) -----------------------------------------

    function waitForServer(oldBoot, altUrl) {
        var started = Date.now();
        function poll() {
            api('GET', '/api/system/info').then(function (i) {
                if (i.success && i.bootId !== oldBoot) {
                    say('Server is back up, reloading the page...', false);
                    window.location.reload();
                } else if (Date.now() - started > 90000) {
                    say('The server has not come back after 90 s.' + (altUrl ? ' It may now be at ' + altUrl + '.' : '') +
                        ' Check the server console. If it does not start, put back a backup from data/config-backups.', true);
                    setBusy(false);
                } else {
                    setTimeout(poll, 1500);
                }
            });
        }
        setTimeout(poll, 1500);
    }

    el('cfgRestart').addEventListener('click', function () {
        if (busy) { return; }
        var dlg = el('cfgConfirm');
        // When the listen address changes, this page may have to be opened at the new one.
        var addr = info && info.pending && info.pending.indexOf('server') !== -1 ? (function () {
            try { return JSON.parse(info.text).server; } catch (e) { return ''; }
        })() : '';
        var altUrl = '';
        var host = window.location.hostname;
        if (addr && ['*', '+', '0.0.0.0', '::'].indexOf(addr) === -1 && addr !== window.location.hostname) {
            host = addr;
            altUrl = window.location.protocol + '//' + host + '/system/config';
        }
        // Turning HTTPS on or off moves this page. It cannot see the server at the new address,
        // because the browser blocks a certificate nobody has accepted yet.
        var newProtocol = '';
        if (info && info.pending && info.pending.indexOf('https') !== -1) {
            var wanted = '';
            try { wanted = JSON.parse(info.text).https === true ? 'https:' : 'http:'; } catch (e) { }
            if (wanted && wanted !== window.location.protocol) {
                newProtocol = wanted;
                altUrl = newProtocol + '//' + host + '/system/config';
            }
        }
        el('cfgAddrWarn').hidden = !altUrl;
        el('cfgAddrWarn').textContent = !altUrl ? '' :
            newProtocol ? 'This page moves to ' + altUrl + '.' + (newProtocol === 'https:' ? ' The browser will warn about the certificate the first time.' : '') :
            'The server will listen on ' + addr + ' after the restart. If this page stops answering, open ' + altUrl + '.';
        dlg.addEventListener('close', function onClose() {
            dlg.removeEventListener('close', onClose);
            if (dlg.returnValue !== 'ok') { return; }
            setBusy(true);
            api('GET', '/api/system/info').then(function (before) {
                api('POST', '/api/system/restart', { confirm: 'restart' }).then(function (r) {
                    if (!r.success && !r.offline) {
                        say(r.error || 'Restart failed', true);
                        setBusy(false);
                        return;
                    }
                    if (newProtocol) {
                        say('Restarting. Opening ' + altUrl + ' in 20 seconds...', false);
                        setTimeout(function () { window.location.href = altUrl; }, 20000);
                        return;
                    }
                    say((r.message || 'Restarting') + '...', false);
                    waitForServer(before.bootId, altUrl);
                });
            });
        });
        dlg.returnValue = 'cancel';
        dlg.showModal();
        el('cfgConfirmOk').focus();
    });

    // ---- wiring ---------------------------------------------------------------------

    el('cfgTabForm').addEventListener('click', function () { showView('form'); });
    el('cfgTabJson').addEventListener('click', function () { showView('json'); });
    jsonEl.addEventListener('input', function () { el('cfgJsonError').textContent = ''; updateDirty(); });
    el('cfgSave').addEventListener('click', save);
    el('cfgUndo').addEventListener('click', function () {
        lastErrors = [];
        fillList(el('cfgWarnings'), []);
        el('cfgJsonError').textContent = '';
        loadText(savedText || (info && info.text) || '{}', true);
        say('Changes undone.', false);
    });
    // With unsaved edits, Refresh only updates the backup list and the restart note.
    el('cfgRefresh').addEventListener('click', function () {
        if (busy) { return; }
        say('', false);
        if (!updateDirty()) { refresh(); return; }
        api('GET', '/api/system/config').then(function (r) {
            if (!r.success) { return; }
            info.pending = r.pending;
            renderRestart(r);
            renderBackups(r.backups);
        });
    });
    window.addEventListener('beforeunload', function (e) {
        if (!busy && updateDirty()) { e.preventDefault(); e.returnValue = ''; }
    });

    refresh();
})();
