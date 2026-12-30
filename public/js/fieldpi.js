// Field Pis page (/fieldpi): what each GPIO pin does on the Raspberry Pis.
// Talks only to this server's /api/fieldpi routes; the server calls the Pis.
(function () {
    'use strict';

    var SERVICES = { ledout: 'Lights', estop: 'Stop buttons', sensorin: 'Score sensors' };
    var data = null;     // what the Pi last sent
    var edit = {};       // pin -> { use, normally_open }, as shown on the page
    var loads = 0;       // newest load, so a slow answer for another Pi is dropped

    function el(id) { return document.getElementById(id); }
    function node(tag, cls, text) {
        var n = document.createElement(tag);
        if (cls) { n.className = cls; }
        if (text !== undefined) { n.textContent = text; }
        return n;
    }
    // the key is saved on the E-Stops page
    function getKey() { try { return localStorage.getItem('wzEstopKey') || ''; } catch (e) { return ''; } }

    function say(text, isError) {
        el('fpMsg').textContent = text;
        el('fpMsg').className = 'fk-msg' + (text ? (isError ? ' error' : ' ok') : '');
    }

    function api(method, path, body, tries) {
        var opts = { method: method, headers: { 'X-EStop-Key': getKey() }, cache: 'no-store' };
        if (body !== undefined) {
            opts.headers['Content-Type'] = 'application/json';
            opts.body = JSON.stringify(body);
        }
        return fetch('/api/fieldpi' + path, opts).then(function (res) {
            // the server talks to one Pi at a time and sent nothing yet, so this is safe to repeat
            if (res.status === 503 && (tries || 0) < 12) {
                return new Promise(function (go) { setTimeout(go, 400 + Math.random() * 400); })
                    .then(function () { return api(method, path, body, (tries || 0) + 1); });
            }
            return res.json().catch(function () { return { success: false, error: 'HTTP ' + res.status }; });
        }).catch(function (err) { return { success: false, error: 'Server did not answer: ' + err.message }; });
    }

    function ask(title, lines, note, yes) {
        return new Promise(function (resolve) {
            var d = el('fpDialog');
            el('fpDialogTitle').textContent = title;
            el('fpDialogList').textContent = '';
            lines.forEach(function (l) { el('fpDialogList').appendChild(node('li', '', l)); });
            el('fpDialogNote').textContent = note;
            el('fpYes').textContent = yes;
            var answer = false;
            el('fpYes').onclick = function () { answer = true; d.close(); };
            el('fpNo').onclick = function () { d.close(); };
            d.onclose = function () { resolve(answer); };
            d.showModal();
        });
    }

    function piId() { return el('fpPick').value; }
    function useOf(id) { return data.uses.filter(function (u) { return u.id === id; })[0]; }
    function labelOf(item) { return item ? useOf(item.use).label + (item.normally_open ? ' (normally open)' : '') : 'Unused'; }
    function same(a, b) { return (a ? a.use : '') === (b ? b.use : '') && !!(a && a.normally_open) === !!(b && b.normally_open); }
    function changedPins() { return Object.keys(data.header).filter(function (p) { return !same(data.pins[p], edit[p]); }); }
    function hasButtons() { return Object.keys(edit).some(function (p) { return edit[p].use.indexOf('estop.') === 0; }); }
    function settingsChanged() {
        return hasButtons() && (el('fpDevice').value.trim() !== data.settings.device || el('fpServer').value.trim() !== data.settings.server);
    }

    // Marks edits, and finds a relay that is on two pins.
    function refresh() {
        var seen = {};
        var clash = '';
        Object.keys(edit).forEach(function (p) {
            var u = useOf(edit[p].use);
            if (u.many) { return; }
            if (seen[u.id]) { clash = u.label + ' is on GPIO ' + seen[u.id] + ' and GPIO ' + p + '. Choose one.'; }
            seen[u.id] = p;
        });
        Array.prototype.forEach.call(el('fpPins').children, function (row) {
            var p = row.getAttribute('data-pin');
            var item = edit[p];
            row.classList.toggle('changed', !same(data.pins[p], item));
            row.setAttribute('data-service', item ? item.use.split('.')[0] : '');
            row.querySelector('.fp-no').hidden = !(item && item.use.indexOf('estop.') === 0);
        });
        el('fpSettings').hidden = !hasButtons();
        var dirty = changedPins().length > 0 || settingsChanged();
        el('fpApply').disabled = !dirty || !!clash;
        el('fpUndo').disabled = !dirty;
        if (clash) { say(clash, true); } else if (el('fpMsg').getAttribute('data-clash')) { say(''); }
        el('fpMsg').toggleAttribute('data-clash', !!clash);
        if (clash) { el('fpMsg').setAttribute('data-clash', '1'); }
    }

    function drawPins() {
        var box = el('fpPins');
        box.textContent = '';
        Object.keys(data.header).sort(function (a, b) { return a - b; }).forEach(function (p) {
            var row = node('div', 'fp-pin');
            row.setAttribute('data-pin', p);
            var name = node('label', 'fp-gpio', 'GPIO ' + p);
            name.htmlFor = 'fpPin' + p;
            name.appendChild(node('small', '', 'header pin ' + data.header[p]));
            var pick = node('select');
            pick.id = 'fpPin' + p;
            pick.appendChild(new Option('Unused', ''));
            Object.keys(SERVICES).forEach(function (s) {
                var g = document.createElement('optgroup');
                g.label = SERVICES[s];
                data.uses.forEach(function (u) { if (u.service === s) { g.appendChild(new Option(u.label, u.id)); } });
                pick.appendChild(g);
            });
            pick.value = edit[p] ? edit[p].use : '';
            var no = node('label', 'fk-check fp-no');
            var box2 = node('input');
            box2.type = 'checkbox';
            box2.checked = !!(edit[p] && edit[p].normally_open);
            no.appendChild(box2);
            no.appendChild(document.createTextNode(' Normally open'));
            function change() {
                if (!pick.value) { delete edit[p]; }
                else {
                    edit[p] = { use: pick.value };
                    if (pick.value.indexOf('estop.') === 0) { edit[p].normally_open = box2.checked; }
                }
                refresh();
            }
            pick.addEventListener('change', change);
            box2.addEventListener('change', change);
            row.appendChild(name);
            row.appendChild(pick);
            row.appendChild(no);
            box.appendChild(row);
        });
        refresh();
    }

    function drawServices() {
        var box = el('fpServices');
        box.textContent = '';
        data.services.forEach(function (s) {
            var item = node('div', 'fp-service');
            var bad = s.pins > 0 && !s.running;
            item.appendChild(node('strong', '', SERVICES[s.name] || s.name));
            item.appendChild(node('span', 'fk-pill' + (s.running ? ' on' : bad ? ' off' : ''), s.running ? 'running' : bad ? 'NOT RUNNING' : 'off, no pins'));
            if (s.pins) {
                var b = node('button', 'btn-ghost', 'Restart');
                b.type = 'button';
                b.addEventListener('click', function () { restart(s.name); });
                item.appendChild(b);
            }
            box.appendChild(item);
        });
    }

    function load() {
        var mine = ++loads;
        var id = piId();
        el('fpPinsCard').hidden = true;
        el('fpServices').textContent = '';
        data = null;
        if (!id) { return Promise.resolve(false); }
        return api('GET', '/' + id + '/pins').then(function (r) {
            if (mine !== loads) { return false; }
            if (!r.success) { say(r.error, true); return false; }
            data = r;
            edit = JSON.parse(JSON.stringify(r.pins));
            el('fpDevice').value = r.settings.device;
            el('fpServer').value = r.settings.server;
            // a suggestion for a Pi that has none; localhost would be the Pi itself
            if (!r.settings.server && !/^(localhost|127\.|\[)/.test(location.hostname)) { el('fpServer').value = 'http://' + location.host; }
            drawServices();
            drawPins();
            el('fpPinsCard').hidden = false;
            if (r.problem) { say('This Pi has a problem with its pin list: ' + r.problem, true); }
            return true;
        });
    }

    function loadList(select) {
        return api('GET', '/list').then(function (r) {
            if (!r.success) { say(r.error, true); return; }
            var pick = el('fpPick');
            var keep = select || pick.value;
            pick.textContent = '';
            r.pis.forEach(function (p) { pick.appendChild(new Option(p.name + ' (' + p.host + ')', p.id)); });
            if (r.pis.some(function (p) { return p.id === keep; })) { pick.value = keep; }
            el('fpPickCard').hidden = !r.pis.length;
            return load();
        });
    }

    // Sends a change. If a match is on, asks once more.
    function sendGuarded(path, body) {
        return api('POST', path, body).then(function (r) {
            if (r.success || r.reason !== 'match') { return r; }
            return ask('A match is on', [], r.error + '. Services restart on the Pi, and stop buttons count as pressed for a few seconds. That can stop robots or abort the match.', 'Do it anyway').then(function (yes) {
                if (!yes) { return { success: false, error: 'Cancelled, nothing was changed' }; }
                body.force = true;
                return api('POST', path, body);
            });
        });
    }

    function follow(id, tries) {
        return api('GET', '/' + id + '/pins').then(function (r) {
            if (r.success && r.apply.state !== 'running') { return r.apply; }
            if (tries <= 0) { return { state: 'failed', message: 'No answer about the change. Reload to see what the Pi is doing.', warnings: [] }; }
            return new Promise(function (go) { setTimeout(go, 1000); }).then(function () { return follow(id, tries - 1); });
        });
    }

    function lock(on) {
        Array.prototype.forEach.call(document.querySelectorAll('#mainview button, #mainview select, #mainview input'), function (b) {
            if (!b.closest('dialog')) { b.disabled = on; }
        });
        if (!on && data) { refresh(); }
    }

    function applyChanges() {
        var id = piId();
        var pins = changedPins();
        var lines = pins.map(function (p) { return 'GPIO ' + p + ': ' + labelOf(data.pins[p]) + ' → ' + labelOf(edit[p]); });
        if (settingsChanged()) { lines.push('Stop button settings: ' + el('fpDevice').value.trim() + ', ' + el('fpServer').value.trim()); }
        var outputs = pins.filter(function (p) { return edit[p] && useOf(edit[p].use).output; });
        var note = 'The services that use these pins restart.';
        if (outputs.length) {
            note = 'GPIO ' + outputs.join(', ') + ' will drive power. Make sure no button or sensor is wired there, or the Pi can be damaged. ' + note;
        }
        var body = { rev: data.rev, pins: edit };
        if (hasButtons()) { body.settings = { server: el('fpServer').value.trim(), device: el('fpDevice').value.trim() }; }
        ask('Apply these changes?', lines, note, 'Apply').then(function (yes) {
            if (!yes) { return; }
            lock(true);
            say('Applying...');
            sendGuarded('/' + id + '/pins', body).then(function (r) {
                if (!r.success) { say(r.error, true); lock(false); return; }
                return follow(id, 40).then(function (a) {
                    return load().then(function () {
                        lock(false);
                        say([a.message].concat(a.warnings).join(' '), a.state !== 'ok' || a.warnings.length > 0);
                    });
                });
            });
        });
    }

    function restart(name) {
        lock(true);
        sendGuarded('/' + piId() + '/restart', { service: name }).then(function (r) {
            lock(false);
            say(r.success ? (SERVICES[name] + ' restarted') : r.error, !r.success);
        });
    }

    el('fpPick').addEventListener('change', function () { say(''); load(); });
    el('fpReload').addEventListener('click', function () { say(''); load(); });
    el('fpUndo').addEventListener('click', function () { say(''); load(); });
    el('fpApply').addEventListener('click', applyChanges);
    el('fpDevice').addEventListener('input', function () { if (data) { refresh(); } });
    el('fpServer').addEventListener('input', function () { if (data) { refresh(); } });
    el('fpRemove').addEventListener('click', function () {
        ask('Remove this Pi from the list?', [], 'The Pi keeps running with the pins it has.', 'Remove').then(function (yes) {
            if (!yes) { return; }
            api('POST', '/' + piId() + '/remove', {}).then(function (r) { say(r.success ? 'Removed' : r.error, !r.success); return r.success && loadList(); });
        });
    });
    function showHow() {
        var ssh = el('fpHow').value === 'ssh';
        el('fpLogin').hidden = !ssh;
        el('fpKeyRow').hidden = ssh;
        el('fpUser').required = el('fpPassword').required = ssh;
        el('fpKey').required = !ssh;
        el('fpHowNote').textContent = ssh ?
            'Installs the Pi services if they are missing. The login is used once and is not saved.' :
            'install-services.sh prints the address and key on the Pi. The key is also in manager/key.';
    }
    // What the server wants confirmed before it goes on, by its reason code: title, text, button, field to set
    var CONFIRM = {
        hostkey: ['Is this a different Pi?', function (body) {
            return body.host + ' now answers with a different SSH host key. That is normal if the Pi or its SD card was replaced. ' +
                'If not, another device may be using its address, and it would get this password.';
        }, 'Log in anyway', 'newHostKey'],
        replace: ['Replace what runs on this Pi?', function (body, r) {
            return r.error + '. Installing replaces that. Lights and sensors start with the standard pins, so any pins changed in the old ' +
                'program are lost and can drive the wrong wire. Stop buttons have to be assigned again on this page.';
        }, 'Replace', 'replace'],
        match: ['A match is on', function (body, r) {
            return r.error + '. Installing restarts the services on the Pi. If it has stop buttons, that can stop robots or abort the match.';
        }, 'Install anyway', 'force']
    };
    function addPi(body) {
        say(body.user ? 'Logging in to the Pi...' : 'Checking the Pi...');
        return api('POST', '/register', body).then(function (r) {
            var c = CONFIRM[r.reason];
            if (r.success || !c || body[c[3]]) { return r; }
            return ask(c[0], [], c[1](body, r), c[2]).then(function (yes) {
                if (!yes) { return { success: false, error: 'Cancelled, nothing was changed' }; }
                body[c[3]] = true;
                return addPi(body);
            });
        });
    }

    // Waits for the server's install on a Pi, also after this page was reloaded
    function followInstall(misses) {
        return api('GET', '/install').then(function (r) {
            var state = r.success ? r.install.state : '';
            if (r.success && r.install.note) { el('fpInstallNote').textContent = r.install.note; }
            if (state === 'ok') {
                say('Installed version ' + r.install.version + ' on ' + r.install.host + '. Choose its pins below. The button service starts once a pin has a button.');
                return loadList(r.install.id);
            }
            if (state === 'failed') {
                say(r.install.message, true);
                if (r.install.detail) { el('fpInstallLog').textContent = r.install.detail; el('fpInstallLog').hidden = false; }
                return;
            }
            misses = state ? 0 : misses + 1;
            if (state === 'none' || misses > 30) { say('The server restarted or stopped answering during the install. Add the Pi again.', true); return; }
            if (state) { say('Installing the services on ' + r.install.host + '. This can take a few minutes.'); }
            return new Promise(function (go) { setTimeout(go, 2000); }).then(function () { return followInstall(misses); });
        });
    }
    function installing() {
        el('fpAddBtn').disabled = true;
        return followInstall(0).then(function () { el('fpAddBtn').disabled = false; });
    }
    el('fpHow').addEventListener('change', showHow);
    el('fpAdd').addEventListener('submit', function (e) {
        e.preventDefault();
        var body = { name: el('fpName').value, host: el('fpHost').value, port: el('fpPort').value };
        if (el('fpHow').value === 'ssh') {
            body.user = el('fpUser').value;
            body.password = el('fpPassword').value;
        } else {
            body.key = el('fpKey').value;
        }
        el('fpAddBtn').disabled = true;
        el('fpInstallLog').hidden = true;
        el('fpInstallNote').textContent = '';
        addPi(body).then(function (r) {
            el('fpAddBtn').disabled = false;
            if (!r.success) { say(r.error, true); return; }
            el('fpAdd').reset();
            showHow();
            if (r.installing) { installing(); return; }
            say('Added');
            loadList(r.id);
        });
    });
    showHow();
    el('fpKeyNote').textContent = getKey() ? '' : 'Changes need the E-stop key. Save it on the E-Stops page (Field menu) in this browser first.';
    function saySource(text, isError) {
        el('fpSourceMsg').textContent = text;
        el('fpSourceMsg').className = 'fk-msg' + (text ? (isError ? ' error' : ' ok') : '');
    }
    function showDeployKey(key) {
        el('fpPublic').value = key;
        el('fpDeploy').hidden = el('fpCopyKey').hidden = !key;
        el('fpMakeKey').hidden = !!key;
    }
    el('fpMakeKey').addEventListener('click', function () {
        api('POST', '/source/key', {}).then(function (r) {
            if (!r.success) { saySource(r.error, true); return; }
            showDeployKey(r.publicKey);
            saySource('Created. Copy it and add it on GitHub, then test access.');
        });
    });
    el('fpCopyKey').addEventListener('click', function () {
        // navigator.clipboard only exists on https pages, and this server is plain http
        el('fpPublic').select();
        var ok = false;
        try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
        saySource(ok ? 'Copied' : 'Could not copy. Select the key and copy it yourself.', !ok);
    });
    el('fpTestSource').addEventListener('click', function () {
        saySource('Checking...');
        el('fpTestSource').disabled = true;
        api('POST', '/source/test', {}).then(function (r) {
            el('fpTestSource').disabled = false;
            saySource(r.success ? 'This server can read the repo' : r.error, !r.success);
        });
    });
    api('GET', '/source').then(function (r) {
        if (!r.success || !r.repo) { return; }    // only GitHub has deploy keys
        el('fpRepo').textContent = r.repo;
        el('fpRepo').href = 'https://github.com/' + r.repo;
        el('fpAddKey').href = 'https://github.com/' + r.repo + '/settings/keys/new';
        showDeployKey(r.publicKey);
        el('fpSourceCard').hidden = false;
    });

    loadList().then(function () {
        return api('GET', '/install').then(function (r) { if (r.success && r.install.state === 'running') { installing(); } });
    });
})();
