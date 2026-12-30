// FreeKiosk module pages: /kiosk (list) and /kiosk/:id (one kiosk).
// Talks only to this server's /api/kiosk routes; the server calls the tablets.
(function () {
    'use strict';

    var main = document.getElementById('mainview');
    if (!main) { return; }
    var page = main.getAttribute('data-fk-page');
    var msgEl = document.getElementById('fkMsg');

    function el(id) { return document.getElementById(id); }

    function say(text, isError) {
        if (!msgEl) { return; }
        msgEl.textContent = text;
        msgEl.className = 'fk-msg' + (isError ? ' error' : ' ok');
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
            return { success: false, error: 'Server did not answer: ' + err.message };
        });
    }

    // Tablets get plain HTTP addresses: FreeKiosk does not open a page with a self-signed
    // certificate, and the server lets registered tablets stay on HTTP.
    var kioskOrigin = window.location.origin.replace(/^https:/, 'http:');

    // Links to this server's own display pages, for the URL boxes.
    function fillPages() {
        var list = el('fkPages');
        if (!list) { return; }
        var pages = ['/arena/final', '/arena/Audiance/game', '/arena/Announcer', '/arena/scorekeeper',
            '/arena/station/R1', '/arena/station/R2', '/arena/station/R3',
            '/arena/station/B1', '/arena/station/B2', '/arena/station/B3', '/'];
        pages.forEach(function (p) {
            var o = document.createElement('option');
            o.value = kioskOrigin + p;
            list.appendChild(o);
        });
    }

    var STATIONS = [['R1', 'Red 1'], ['R2', 'Red 2'], ['R3', 'Red 3'], ['B1', 'Blue 1'], ['B2', 'Blue 2'], ['B3', 'Blue 3']];

    function stationUrl(code, small) {
        return kioskOrigin + '/arena/station/' + code + (small ? '?small=1' : '');
    }

    // Red 1-3 / Blue 1-3 buttons that put a station's sign page in a URL box and,
    // with data-fk-send, press that send button straight away.
    function fillStations() {
        Array.prototype.forEach.call(document.querySelectorAll('[data-fk-fill]'), function (box) {
            var target = el(box.getAttribute('data-fk-fill'));
            if (!target) { return; }
            var smallLabel = document.createElement('label');
            smallLabel.className = 'fk-check';
            var small = document.createElement('input');
            small.type = 'checkbox';
            smallLabel.appendChild(small);
            smallLabel.appendChild(document.createTextNode(' Number only'));
            var sendBtn = el(box.getAttribute('data-fk-send') || '');
            STATIONS.forEach(function (st) {
                var b = document.createElement('button');
                b.type = 'button';
                b.className = 'btn ' + (st[0].charAt(0) === 'R' ? 'btn-red' : 'btn-blue');
                b.textContent = st[1];
                b.setAttribute('data-fk-station', st[0]);
                b.addEventListener('click', function () {
                    target.value = stationUrl(st[0], small.checked);
                    target.dispatchEvent(new Event('input', { bubbles: true }));
                    if (sendBtn) { sendBtn.click(); } else { target.focus(); }
                });
                box.appendChild(b);
            });
            box.appendChild(smallLabel);
        });
    }

    function pill(node, online, text) {
        node.textContent = text || (online ? 'online' : 'offline');
        node.className = 'fk-pill ' + (online ? 'on' : 'off');
    }

    function td(text) {
        var c = document.createElement('td');
        c.textContent = text == null ? '' : text;
        return c;
    }

    function fmtUptime(sec) {
        if (typeof sec !== 'number') { return '-'; }
        var d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
        return (d ? d + 'd ' : '') + h + 'h ' + m + 'm';
    }

    function get(obj, path) {
        return path.split('.').reduce(function (o, k) { return o == null ? undefined : o[k]; }, obj);
    }

    function show(v, suffix) {
        if (v === undefined || v === null || v === '') { return '-'; }
        if (v === true) { return 'yes'; }
        if (v === false) { return 'no'; }
        return String(v) + (suffix || '');
    }

    function formData(form) {
        var data = {};
        Array.prototype.forEach.call(form.elements, function (f) {
            if (!f.name) { return; }
            if (f.type === 'checkbox') { data[f.name] = f.checked; }
            else { data[f.name] = f.value; }
        });
        return data;
    }

    // ------------------------------------------------------------ list page
    function initList() {
        var rows = el('fkRows');

        function loadStatus(k, cells) {
            api('GET', '/api/kiosk/' + k.id + '/status').then(function (r) {
                var s = r.status || {};
                if (r.online) {
                    var bits = [];
                    if (get(s, 'screen.on') === false) { bits.push('screen off'); }
                    else if (get(s, 'screen.screensaverActive')) { bits.push('screensaver'); }
                    if (get(s, 'battery.level') != null) { bits.push(s.battery.level + '% battery' + (s.battery.charging ? ' (charging)' : '')); }
                    pill(cells.state, true, 'online' + (bits.length ? ', ' + bits.join(', ') : ''));
                    cells.showing.textContent = get(s, 'webview.currentUrl') || s.displayMode || '-';
                } else {
                    pill(cells.state, false, 'offline');
                    cells.state.title = r.error || '';
                    cells.showing.textContent = r.error || '-';
                }
            });
        }

        function load() {
            api('GET', '/api/kiosk/list').then(function (r) {
                rows.innerHTML = '';
                var kiosks = (r && r.kiosks) || [];
                if (!kiosks.length) {
                    var tr = document.createElement('tr');
                    var c = td('No kiosks registered yet. Add one below.');
                    c.colSpan = 5; c.className = 'note';
                    tr.appendChild(c); rows.appendChild(tr);
                    return;
                }
                kiosks.forEach(function (k) {
                    var tr = document.createElement('tr');
                    var nameCell = document.createElement('td');
                    var a = document.createElement('a');
                    a.href = '/kiosk/' + k.id; a.textContent = k.name;
                    nameCell.appendChild(a);
                    if (k.location) {
                        var small = document.createElement('div');
                        small.className = 'note'; small.textContent = k.location;
                        nameCell.appendChild(small);
                    }
                    tr.appendChild(nameCell);
                    tr.appendChild(td(k.host + ':' + k.port + (k.hasKey ? '' : ' (no key)')));
                    var stateCell = document.createElement('td');
                    var state = document.createElement('span');
                    pill(state, false, 'checking'); state.className = 'fk-pill';
                    stateCell.appendChild(state);
                    tr.appendChild(stateCell);
                    var showing = td('');
                    showing.className = 'fk-url';
                    tr.appendChild(showing);
                    var act = document.createElement('td');
                    act.className = 'fk-actions';
                    var reload = document.createElement('button');
                    reload.type = 'button'; reload.className = 'btn btn-ghost'; reload.textContent = 'Reload';
                    reload.addEventListener('click', function () {
                        api('POST', '/api/kiosk/' + k.id + '/command', { action: 'reload' }).then(function (res) {
                            say(res.success ? k.name + ': reloaded' : k.name + ': ' + res.error, !res.success);
                        });
                    });
                    var manage = document.createElement('a');
                    manage.className = 'btn'; manage.href = '/kiosk/' + k.id; manage.textContent = 'Manage';
                    // Station sign picker: choosing one sends that sign to this kiosk at once.
                    var pick = document.createElement('select');
                    pick.className = 'fk-station-pick';
                    pick.setAttribute('aria-label', 'Show a station sign on ' + k.name);
                    var first = document.createElement('option');
                    first.value = ''; first.textContent = 'Station sign...';
                    pick.appendChild(first);
                    STATIONS.forEach(function (st) {
                        var o = document.createElement('option');
                        o.value = st[0]; o.textContent = st[1];
                        pick.appendChild(o);
                    });
                    pick.addEventListener('change', function () {
                        if (!pick.value) { return; }
                        var label = pick.options[pick.selectedIndex].textContent;
                        say(k.name + ': sending ' + label + ' sign...');
                        api('POST', '/api/kiosk/' + k.id + '/command', { action: 'url', url: stationUrl(pick.value, false) }).then(function (res) {
                            say(res.success ? k.name + ': now showing ' + label : k.name + ': ' + res.error, !res.success);
                            pick.value = '';
                            if (res.success) { setTimeout(load, 1500); }
                        });
                    });
                    act.appendChild(pick); act.appendChild(reload); act.appendChild(manage);
                    tr.appendChild(act);
                    rows.appendChild(tr);
                    loadStatus(k, { state: state, showing: showing });
                });
            });
        }

        el('fkRefresh').addEventListener('click', load);

        Array.prototype.forEach.call(document.querySelectorAll('[data-fk-all]'), function (b) {
            b.addEventListener('click', function () {
                var body = { action: b.getAttribute('data-fk-all') };
                if (body.action === 'url') {
                    body.url = el('fkAllUrl').value.trim();
                    if (!body.url) { say('Enter a URL first', true); return; }
                }
                say('Sending to every kiosk...');
                api('POST', '/api/kiosk/broadcast', body).then(function (r) {
                    if (!r.results) { say(r.error || 'Failed', true); return; }
                    if (!r.results.length) { say('No kiosks registered', true); return; }
                    var bad = r.results.filter(function (x) { return !x.success; });
                    if (!bad.length) { say('Done on all ' + r.results.length + ' kiosks'); }
                    else {
                        say('Failed on ' + bad.map(function (x) { return x.name + ' (' + x.error + ')'; }).join(', '), true);
                    }
                    setTimeout(load, 1500);
                });
            });
        });

        el('fkRegister').addEventListener('submit', function (e) {
            e.preventDefault();
            var form = e.target;
            api('POST', '/api/kiosk/register', formData(form)).then(function (r) {
                if (!r.success) { say(r.error || 'Could not register', true); return; }
                form.reset(); el('fkPort').value = '8080';
                if (r.online) { say('Registered ' + r.kiosk.name + ', FreeKiosk ' + (get(r, 'info.version') || '') + ' answered'); }
                else { say('Registered ' + r.kiosk.name + ', but it did not answer: ' + r.error, true); }
                load();
            });
        });

        load();
        setInterval(load, 30000);
    }

    // ---------------------------------------------------------- device page
    function initDevice() {
        var id = main.getAttribute('data-fk-id');
        var base = '/api/kiosk/' + id;
        var urlTouched = false;
        var sliderBusy = { fkBrightness: false, fkVolume: false };

        function send(body, label) {
            say((label || body.action) + '...');
            return api('POST', base + '/command', body).then(function (r) {
                say(r.success ? (label || body.action) + ': done' : (label || body.action) + ': ' + r.error, !r.success);
                return r;
            });
        }

        function renderStatus(r) {
            var k = r.kiosk || {};
            var s = r.status || {};
            el('fkTitle').textContent = k.name || 'Kiosk';
            document.title = (k.name || 'Kiosk') + ' | WZ Management';
            el('fkSubtitle').textContent = (k.location ? k.location + ' - ' : '') + k.host + ':' + k.port;
            pill(el('fkOnline'), !!r.online);

            // Fill the settings form once.
            var edit = el('fkEdit');
            if (!edit.getAttribute('data-filled')) {
                el('fkName').value = k.name || '';
                el('fkLocation').value = k.location || '';
                el('fkHost').value = k.host || '';
                el('fkPort').value = k.port || 8080;
                el('fkKeyState').textContent = k.hasKey ? 'saved, leave blank to keep' : 'none saved';
                edit.setAttribute('data-filled', '1');
            }

            var dl = el('fkStatus');
            dl.innerHTML = '';
            var items = r.online ? [
                ['Showing', get(s, 'webview.currentUrl') || '-'],
                ['Display mode', show(s.displayMode)],
                ['Screen', get(s, 'screen.on') === false ? 'off' : (get(s, 'screen.screensaverActive') ? 'screensaver' : 'on')],
                ['Brightness', show(get(s, 'screen.brightness'), '%') + (get(s, 'autoBrightness.enabled') ? ' (auto)' : '')],
                ['Volume', show(get(s, 'audio.volume'), '%')],
                ['Battery', show(get(s, 'battery.level'), '%') + (get(s, 'battery.charging') ? ' (charging)' : '')],
                ['Wi-Fi', get(s, 'wifi.connected') ? show(get(s, 'wifi.ssid')) + ' (' + show(get(s, 'wifi.rssi'), ' dBm') + ')' : 'not connected'],
                ['Tablet', [get(s, 'device.manufacturer'), get(s, 'device.model')].filter(Boolean).join(' ') + (get(s, 'device.androidVersion') ? ', Android ' + s.device.androidVersion : '')],
                ['FreeKiosk', show(get(s, 'device.version'))],
                ['Kiosk mode', show(get(s, 'device.kioskMode'))],
                ['Device owner', show(get(s, 'device.isDeviceOwner'))],
                ['Uptime', fmtUptime(get(s, 'device.uptime'))]
            ] : [['Error', r.error || 'Kiosk did not answer']];
            items.forEach(function (it) {
                var dt = document.createElement('dt'); dt.textContent = it[0];
                var dd = document.createElement('dd'); dd.textContent = it[1];
                dl.appendChild(dt); dl.appendChild(dd);
            });

            if (r.online) {
                if (!urlTouched && get(s, 'webview.currentUrl')) { el('fkUrl').value = s.webview.currentUrl; }
                setSlider('fkBrightness', get(s, 'screen.brightness'));
                setSlider('fkVolume', get(s, 'audio.volume'));
            }
        }

        function setSlider(sid, v) {
            if (typeof v !== 'number' || sliderBusy[sid]) { return; }
            el(sid).value = v;
            el(sid + 'Out').textContent = v;
        }

        function load() {
            return api('GET', base + '/status').then(function (r) {
                if (r.success === false && !r.kiosk) {
                    say(r.error || 'Unknown kiosk', true);
                    pill(el('fkOnline'), false, 'unknown');
                    return;
                }
                renderStatus(r);
            });
        }

        el('fkRefresh').addEventListener('click', load);
        el('fkUrl').addEventListener('input', function () { urlTouched = true; });

        el('fkSendUrl').addEventListener('click', function () {
            var url = el('fkUrl').value.trim();
            if (!url) { say('Enter a URL first', true); return; }
            send({ action: 'url', url: url }, 'Open URL').then(function (r) {
                if (r.success) { urlTouched = false; setTimeout(load, 1500); }
            });
        });

        Array.prototype.forEach.call(document.querySelectorAll('[data-fk-action]'), function (b) {
            b.addEventListener('click', function () {
                var q = b.getAttribute('data-fk-confirm');
                if (q && !window.confirm(q)) { return; }
                send({ action: b.getAttribute('data-fk-action') }, b.textContent.trim()).then(function () { setTimeout(load, 1500); });
            });
        });

        Array.prototype.forEach.call(document.querySelectorAll('[data-fk-text]'), function (b) {
            b.addEventListener('click', function () {
                var text = el('fkText').value.trim();
                if (!text) { say('Type a message first', true); return; }
                send({ action: b.getAttribute('data-fk-text'), text: text }, b.textContent.trim());
            });
        });

        [['fkBrightness', 'brightness'], ['fkVolume', 'volume']].forEach(function (pair) {
            var s = el(pair[0]);
            s.addEventListener('input', function () { sliderBusy[pair[0]] = true; el(pair[0] + 'Out').textContent = s.value; });
            s.addEventListener('change', function () {
                send({ action: pair[1], value: parseInt(s.value, 10) }, pair[1] + ' ' + s.value + '%').then(function () {
                    sliderBusy[pair[0]] = false;
                });
            });
        });

        el('fkShotBtn').addEventListener('click', function () {
            var img = el('fkShot');
            say('Taking screenshot...');
            img.onload = function () { img.hidden = false; say('Screenshot updated'); };
            img.onerror = function () { say('Screenshot failed (see the FreeKiosk screenshot notes for external apps)', true); };
            img.src = base + '/screenshot?t=' + Date.now();
        });

        el('fkEdit').addEventListener('submit', function (e) {
            e.preventDefault();
            var body = formData(e.target);
            body.id = id;
            api('POST', '/api/kiosk/register', body).then(function (r) {
                if (!r.success) { say(r.error || 'Could not save', true); return; }
                el('fkKey').value = ''; el('fkClearKey').checked = false;
                el('fkEdit').removeAttribute('data-filled');
                say(r.online ? 'Saved, kiosk answered' : 'Saved, but the kiosk did not answer: ' + r.error, !r.online);
                load();
            });
        });

        el('fkRemove').addEventListener('click', function () {
            if (!window.confirm('Remove this kiosk from the server? The tablet itself is not changed.')) { return; }
            api('POST', base + '/remove').then(function (r) {
                if (r.success) { window.location.href = '/kiosk'; }
                else { say(r.error || 'Could not remove', true); }
            });
        });

        load();
        setInterval(load, 15000);
    }

    fillPages();
    fillStations();
    if (page === 'list') { initList(); }
    if (page === 'device') { initDevice(); }
})();
