// Server Logs page (/system/logs): view, filter and download the server's logs, and the
// systemd journal when the server runs as the wz-server service.
// Talks only to this server's /api/system/logs routes. Secrets are masked by the server.
(function () {
    'use strict';

    function el(id) { return document.getElementById(id); }
    var msgEl = el('logMsg');
    var listEl = el('logList');
    var autoTimer = null;
    var loading = false;
    var searchTimer = null;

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

    function query() {
        var p = new URLSearchParams();
        var which = el('logWhich').value;
        if (which !== 'all') { p.set('log', which); }
        p.set('level', el('logLevel').value);
        p.set('hours', el('logHours').value);
        var q = el('logSearch').value.trim();
        if (q) { p.set('q', q); }
        return p;
    }

    function updateDownload() {
        el('logDownload').href = '/api/system/logs/download?' + query().toString();
        // keep the filters in the address, so a refresh or a shared link shows the same view
        var url = new URL(window.location.href);
        url.search = query().toString();
        if (window.location.search.indexOf('kiosk') >= 0) { url.searchParams.set('kiosk', ''); }
        history.replaceState(null, '', url);
    }

    function fmtTime(t) {
        // "2026-12-17T15:30:00.123-06:00" -> "12/17 15:30:00"
        var m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}:\d{2}:\d{2})/.exec(t || '');
        return m ? (m[2] + '/' + m[3] + ' ' + m[4]) : (t || '');
    }

    function row(e) {
        var tr = node('tr', 'log-row lvl-' + (e.lvl || '').toLowerCase());
        var tt = node('td', 'log-time', fmtTime(e.t));
        tt.title = e.t;
        tr.appendChild(tt);
        var lv = node('td');
        lv.appendChild(node('span', 'log-lvl ' + (e.lvl || '').toLowerCase(), e.lvl));
        tr.appendChild(lv);
        tr.appendChild(node('td', 'log-src', (e.src && e.src !== e.log) ? (e.log + ' / ' + e.src) : e.log));
        var msg = node('td', 'log-text');
        if (e.detail) {
            var d = node('details');
            d.appendChild(node('summary', '', e.msg || '(no message)'));
            d.appendChild(node('pre', 'log-detail', e.detail));
            msg.appendChild(d);
        } else {
            msg.textContent = e.msg;
        }
        tr.appendChild(msg);
        return tr;
    }

    function loadEntries() {
        if (loading) { return; }
        loading = true;
        updateDownload();
        api('GET', '/api/system/logs?' + query().toString()).then(function (r) {
            loading = false;
            if (!r.success) {
                say(r.error || 'Could not read the logs', true);
                return;
            }
            say('');
            // keep open details open across an auto refresh
            var open = {};
            Array.prototype.forEach.call(listEl.querySelectorAll('details[open]'), function (d) {
                open[d.getAttribute('data-key')] = true;
            });
            listEl.innerHTML = '';
            if (!r.entries.length) {
                var tr = node('tr');
                var td = node('td', 'note', 'Nothing logged that matches these filters.');
                td.colSpan = 4;
                tr.appendChild(td);
                listEl.appendChild(tr);
            }
            r.entries.forEach(function (e) {
                var tr = row(e);
                var d = tr.querySelector('details');
                if (d) {
                    var key = e.t + '|' + e.msg;
                    d.setAttribute('data-key', key);
                    if (open[key]) { d.open = true; }
                }
                listEl.appendChild(tr);
            });
            el('logCount').textContent = r.truncated
                ? ('Newest ' + r.entries.length + ' of ' + r.matched + ' entries. Download has up to 50000.')
                : (r.entries.length + (r.entries.length === 1 ? ' entry' : ' entries'));
        });
    }

    function fmtSize(n) {
        if (n < 1024) { return n + ' B'; }
        if (n < 1048576) { return (n / 1024).toFixed(1) + ' KB'; }
        return (n / 1048576).toFixed(1) + ' MB';
    }

    function loadSettings() {
        api('GET', '/api/system/logs/settings').then(function (r) {
            if (!r.success) { return; }
            el('logFolder').textContent = r.folder;
            el('logKept').textContent = r.maxDays + ' days';
            var fl = el('logFiles');
            fl.innerHTML = '';
            if (!r.files.length) {
                var tr = node('tr');
                var td = node('td', 'note', 'No log files yet.');
                td.colSpan = 2;
                tr.appendChild(td);
                fl.appendChild(tr);
            }
            r.files.forEach(function (f) {
                var tr = node('tr');
                tr.appendChild(node('td', 'log-file', f.name));
                tr.appendChild(node('td', '', fmtSize(f.size)));
                fl.appendChild(tr);
            });
            if (r.requests) {
                var until = new Date(r.requestsUntil);
                el('reqState').textContent = 'On: every web request is being logged until ' +
                    until.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) + '.';
                el('reqState').className = 'sys-warn';
            } else {
                el('reqState').textContent = 'Off: only failed requests are logged.';
                el('reqState').className = 'note';
            }
            el('reqOff').hidden = !r.requests;
            el('reqOn').textContent = r.requests ? 'Extend' : 'Log every request';
        });
    }

    function setRequests(minutes) {
        api('POST', '/api/system/logs/requests', { minutes: minutes }).then(function (r) {
            if (!r.success) { say(r.error || 'Could not change request logging', true); return; }
            say(minutes ? 'Logging every web request for ' + minutes + ' minutes.' : 'Request logging turned off.');
            loadSettings();
        });
    }

    function loadJournal() {
        var p = new URLSearchParams();
        p.set('lines', el('jrnLines').value);
        var q = el('jrnSearch').value.trim();
        if (q) { p.set('q', q); }
        el('jrnDownload').href = '/api/system/logs/journal?format=text&' + p.toString();
        api('GET', '/api/system/logs/journal?' + p.toString()).then(function (r) {
            var out = el('jrnOut');
            var note = el('jrnNote');
            if (!r.success || !r.available) {
                note.textContent = (r.reason || r.error || 'The journal could not be read.');
                out.hidden = true;
                el('jrnDownload').hidden = true;
                return;
            }
            note.textContent = r.lines.length + ' lines from ' + r.unit + ', newest at the bottom.';
            out.textContent = r.lines.join('\n');
            out.hidden = false;
            el('jrnDownload').hidden = false;
            out.scrollTop = out.scrollHeight;
        });
    }

    function setAuto(on) {
        if (autoTimer) { clearInterval(autoTimer); autoTimer = null; }
        if (on) { autoTimer = setInterval(function () { if (!document.hidden) { loadEntries(); } }, 5000); }
    }

    // filters from the address, e.g. /system/logs?level=Error&hours=1
    (function readAddress() {
        var p = new URLSearchParams(window.location.search);
        function pick(id, key) {
            var v = p.get(key);
            if (v === null) { return; }
            var s = el(id);
            if (s.tagName === 'SELECT') {
                if (Array.prototype.some.call(s.options, function (o) { return o.value === v; })) { s.value = v; }
            } else {
                s.value = v;
            }
        }
        pick('logWhich', 'log');
        pick('logLevel', 'level');
        pick('logHours', 'hours');
        pick('logSearch', 'q');
    })();

    ['logWhich', 'logLevel', 'logHours'].forEach(function (id) { el(id).addEventListener('change', loadEntries); });
    el('logSearch').addEventListener('input', function () {
        clearTimeout(searchTimer);
        searchTimer = setTimeout(loadEntries, 350);
    });
    el('logRefresh').addEventListener('click', function () { loadEntries(); loadSettings(); });
    el('logAuto').addEventListener('change', function () { setAuto(el('logAuto').checked); });
    el('reqOn').addEventListener('click', function () { setRequests(parseInt(el('reqMinutes').value, 10)); });
    el('reqOff').addEventListener('click', function () { setRequests(0); });
    el('jrnRefresh').addEventListener('click', loadJournal);
    el('jrnLines').addEventListener('change', loadJournal);
    el('jrnSearch').addEventListener('keydown', function (ev) { if (ev.key === 'Enter') { loadJournal(); } });

    loadEntries();
    loadSettings();
    loadJournal();
})();
