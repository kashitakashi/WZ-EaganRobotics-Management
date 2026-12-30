// E-Stops page (/arena/estop): press and clear the stops held by the server.
// Shows what the server says, never what was tapped, so a lit button is a stop the server has.
(function () {
    'use strict';

    var URL_STATE = '/api/arena/estop';
    var KEY = 'wzEstopKey';
    var CONFIRM_MS = 3000;

    function el(id) { return document.getElementById(id); }
    var sendError = '';
    var lastState = null;
    var sends = 0;      // goes up when a press or clear is sent and again when it is answered

    function getKey() { try { return localStorage.getItem(KEY) || ''; } catch (e) { return ''; } }

    function build(boxId, stations) {
        stations.forEach(function (s) {
            var row = document.createElement('div');
            row.className = 'es-row';
            var name = document.createElement('strong');
            name.textContent = (s[0] === 'R' ? 'Red ' : 'Blue ') + s[1];
            row.appendChild(name);
            [['estop', 'E-STOP'], ['astop', 'A-STOP']].forEach(function (t) {
                var cell = document.createElement('div');
                cell.className = 'es-cell';
                var press = document.createElement('button');
                press.type = 'button';
                press.className = 'es-press ' + t[0];
                press.textContent = t[1];
                press.setAttribute('aria-label', t[1] + ' ' + name.textContent);
                var clear = document.createElement('button');
                clear.type = 'button';
                clear.className = 'es-clear';
                clear.textContent = 'Clear';
                clear.setAttribute('aria-label', 'Clear ' + t[1] + ' ' + name.textContent);
                clear.disabled = true;
                [press, clear].forEach(function (b) {
                    b.setAttribute('data-target', s);
                    b.setAttribute('data-type', t[0]);
                    cell.appendChild(b);
                });
                row.appendChild(cell);
            });
            el(boxId).appendChild(row);
        });
    }

    function pill(id, text, on) {
        el(id).textContent = text;
        el(id).className = 'fk-pill ' + (on ? 'on' : 'off');
    }

    function banner(offline) {
        var text = sendError;
        if (!text && offline) { text = 'The server is not answering. Buttons on this page will not work.'; }
        if (!text && lastState && !lastState.plc.online) {
            text = 'The software PLC is not running, so stops pressed here do not reach the robots.';
        } else if (!text && lastState && !lastState.plc.liteConnected) {
            text = 'Cheesy Arena Lite is not connected to the software PLC, so stops pressed here do not reach the robots.';
        }
        el('esBanner').textContent = text;
        el('esBanner').hidden = !text;
    }

    function renderDevices(devices) {
        el('esDevices').hidden = !devices.length;
        var list = el('esDeviceList');
        // only redraw on a change, so a Remove button waiting for its second tap survives
        var sig = JSON.stringify(devices);
        if (list.getAttribute('data-sig') === sig) { return; }
        list.setAttribute('data-sig', sig);
        list.textContent = '';
        devices.forEach(function (d) {
            var row = document.createElement('div');
            row.className = 'es-device';
            var name = document.createElement('strong');
            name.textContent = d.name;
            var state = document.createElement('span');
            state.className = 'fk-pill ' + (d.online ? 'on' : 'off');
            state.textContent = d.online ? 'online' : 'SILENT: its stops count as pressed';
            var note = document.createElement('span');
            note.className = 'note';
            note.textContent = d.buttons.map(function (b) {
                return b.target + ' ' + (b.type === 'estop' ? 'E' : 'A') + (b.pressed ? ' PRESSED' : '');
            }).join(', ');
            row.appendChild(name);
            row.appendChild(state);
            row.appendChild(note);
            if (!d.online) {
                var rm = document.createElement('button');
                rm.type = 'button';
                rm.className = 'btn-ghost es-clear';
                rm.textContent = 'Remove';
                rm.setAttribute('data-device', d.name);
                row.appendChild(rm);
            }
            list.appendChild(row);
        });
    }

    function render(state) {
        lastState = state;
        Array.prototype.forEach.call(document.querySelectorAll('.es-press'), function (b) {
            var t = b.getAttribute('data-target');
            var on = t === 'field' ? state.field : state.stations[t][b.getAttribute('data-type')];
            b.classList.toggle('pressed', on);
            b.setAttribute('aria-pressed', on ? 'true' : 'false');
            var clear = b.parentNode.querySelector('.es-clear');
            // a physical button can only be released at the button
            var mine = t === 'field' ? state.clearable.field : state.clearable.stations[t][b.getAttribute('data-type')];
            b.classList.toggle('held', on && !mine);
            clear.disabled = !mine;
            if (!mine) { disarm(clear); }
        });
        renderDevices(state.devices);
        pill('esServer', 'Server: online', true);
        pill('esPlc', 'Software PLC: ' + (state.plc.online ? 'running' : 'not running'), state.plc.online);
        pill('esLite', 'Cheesy Arena Lite: ' + (state.plc.liteConnected ? 'connected' : 'not connected'), state.plc.liteConnected);
        banner(false);
    }

    function call(opts, path) {
        var isPoll = opts.method === 'GET';
        if (!isPoll) { sends++; }
        var before = sends;
        var stop = new AbortController();
        var timer = setTimeout(function () { stop.abort(); }, 3000);
        opts.signal = stop.signal;
        opts.cache = 'no-store';
        return fetch(URL_STATE + (path || ''), opts).then(function (res) {
            return res.json().then(function (body) {
                if (!res.ok || !body.success) { throw new Error(body.error || 'HTTP ' + res.status); }
                if (!isPoll) { sends++; }
                // a poll that overlapped a press may hold the state from before it
                if (!isPoll || before === sends) { render(body); }
            });
        }).finally(function () { clearTimeout(timer); });
    }

    function post(what, body, path) {
        return call({
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'X-EStop-Key': getKey() },
            body: JSON.stringify(body)
        }, path).then(function () { sendError = ''; banner(false); }, function (err) {
            sendError = what + ' was NOT sent: ' + (err.name === 'AbortError' ? 'the server did not answer' : err.message);
            banner(false);
        });
    }

    function send(target, type, action) {
        var what = (action === 'press' ? 'STOP' : 'Clear') + ' for ' + (target === 'field' ? 'the field' : target);
        return post(what, { target: target, type: type, action: action });
    }

    function disarm(b) {
        if (!b.hasAttribute('data-armed')) { return; }
        clearTimeout(Number(b.getAttribute('data-armed')));
        b.removeAttribute('data-armed');
        b.textContent = b.getAttribute('data-text');
    }

    // A press goes out on the first tap. A clear needs a second tap.
    document.addEventListener('click', function (e) {
        var b = e.target.closest('.es-press, .es-clear');
        if (!b) { return; }
        var target = b.getAttribute('data-target');
        var type = b.getAttribute('data-type');
        if (b.classList.contains('es-press')) { send(target, type, 'press'); return; }
        if (b.hasAttribute('data-armed')) {
            disarm(b);
            var device = b.getAttribute('data-device');
            if (device) { post('Remove ' + device, { device: device }, '/buttons/remove'); } else { send(target, type, 'clear'); }
            return;
        }
        b.setAttribute('data-text', b.textContent);
        b.textContent = 'Tap again';
        b.setAttribute('data-armed', String(setTimeout(function () { disarm(b); }, CONFIRM_MS)));
    });

    function keyNote() { el('esKeyNote').textContent = getKey() ? 'A key is saved.' : 'No key saved: the buttons will not work.'; }
    el('esKeyForm').addEventListener('submit', function (e) {
        e.preventDefault();
        try { localStorage.setItem(KEY, el('esKey').value.trim()); } catch (err) { /* private browsing */ }
        el('esKey').value = '';
        sendError = '';
        keyNote();
        banner(false);
    });

    function poll() {
        call({ method: 'GET' }).catch(function () {
            pill('esServer', 'Server: not answering', false);
            pill('esPlc', 'Software PLC: unknown', false);
            pill('esLite', 'Cheesy Arena Lite: unknown', false);
            banner(true);
        }).then(function () { setTimeout(poll, 500); });
    }

    build('esRed', ['R1', 'R2', 'R3']);
    build('esBlue', ['B1', 'B2', 'B3']);
    keyNote();
    poll();
})();
