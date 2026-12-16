// System module page (/system): git status and updates, restart and shut down.
// Talks only to this server's /api/system routes.
(function () {
    'use strict';

    function el(id) { return document.getElementById(id); }
    var msgEl = el('sysMsg');
    var outEl = el('sysOut');
    var busy = false;
    var lastStatus = null;

    function say(text, isError) {
        msgEl.textContent = text;
        msgEl.className = 'sys-msg' + (text ? (isError ? ' error' : ' ok') : '');
    }

    function show(text) { outEl.textContent = text || '(no output)'; }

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
        Array.prototype.forEach.call(document.querySelectorAll('#mainview button'), function (b) {
            if (!b.closest('dialog')) { b.disabled = on; }
        });
    }

    function text(id, value) { el(id).textContent = value; }

    function ago(iso) {
        if (!iso) { return 'never'; }
        var d = new Date(iso);
        var mins = Math.round((Date.now() - d.getTime()) / 60000);
        var when = d.toLocaleString();
        if (mins < 1) { return when + ' (just now)'; }
        if (mins < 120) { return when + ' (' + mins + ' min ago)'; }
        return when;
    }

    function duration(sec) {
        var h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60);
        if (h > 0) { return h + ' h ' + m + ' min'; }
        if (m > 0) { return m + ' min'; }
        return sec + ' s';
    }

    // Confirmation box. Resolves true only when the operator presses the confirm button.
    function confirmBox(title, body, okLabel, danger) {
        var dlg = el('sysConfirm');
        text('sysConfirmTitle', title);
        text('sysConfirmText', body);
        var ok = el('sysConfirmOk');
        ok.textContent = okLabel;
        ok.className = 'btn' + (danger ? ' btn-danger' : '');
        return new Promise(function (resolve) {
            dlg.addEventListener('close', function onClose() {
                dlg.removeEventListener('close', onClose);
                resolve(dlg.returnValue === 'ok');
            });
            dlg.returnValue = 'cancel';
            dlg.showModal();
            el('sysConfirmOk').focus();
        });
    }

    function loadStatus() {
        return api('GET', '/api/system/git/status').then(function (s) {
            if (!s.success) {
                text('sysBranch', 'Unavailable');
                show(s.error);
                el('sysPull').disabled = el('sysSwitch').disabled = el('sysFetch').disabled = true;
                return;
            }
            lastStatus = s;
            text('sysBranch', s.detached ? 'Detached HEAD (no branch)' : s.branch);
            text('sysCommit', s.commit ? s.commit.short + ' ' + s.commit.subject + ' (' + s.commit.author + ', ' + s.commit.date + ')' : '');
            var up = el('sysUpstream');
            if (!s.upstream) {
                up.textContent = 'No remote branch';
                up.className = 'sys-warn';
            } else {
                var parts = [];
                if (s.behind) { parts.push(s.behind + ' behind'); }
                if (s.ahead) { parts.push(s.ahead + ' ahead'); }
                up.textContent = s.upstream + ' (' + (parts.length ? parts.join(', ') : 'up to date') + ')';
                up.className = s.behind || s.ahead ? 'sys-warn' : '';
            }
            text('sysRemote', s.remoteUrl || '');
            text('sysFetched', ago(s.lastFetch));
            var ch = el('sysChanges');
            ch.textContent = s.changes.length ? s.changes.length + ' changed file(s): ' + s.changes.join(', ') : 'None';
            ch.className = s.changes.length ? 'sys-warn' : '';

            var pick = el('sysBranchPick');
            var keep = pick.value;
            pick.innerHTML = '';
            var local = s.branches.local || [], remote = s.branches.remote || [];
            function group(label, names) {
                if (!names.length) { return; }
                var g = document.createElement('optgroup');
                g.label = label;
                names.forEach(function (n) {
                    var o = document.createElement('option');
                    o.value = n;
                    o.textContent = n + (n === s.branch ? ' (current)' : '');
                    g.appendChild(o);
                });
                pick.appendChild(g);
            }
            group('On this server', local);
            // Remote branches that already have a local copy are listed once, under local.
            group('Remote', remote.filter(function (r) { return local.indexOf(r.slice(r.indexOf('/') + 1)) < 0; }));
            pick.value = keep && Array.prototype.some.call(pick.options, function (o) { return o.value === keep; }) ? keep : s.branch;
            if (!busy) { el('sysPull').disabled = !s.upstream; }
        });
    }

    function loadLog() {
        return api('GET', '/api/system/git/log').then(function (r) {
            var body = el('sysLog');
            body.innerHTML = '';
            if (!r.success) {
                var tr = document.createElement('tr');
                var td = document.createElement('td');
                td.colSpan = 4; td.className = 'note'; td.textContent = r.error || 'No commits';
                tr.appendChild(td); body.appendChild(tr);
                return;
            }
            r.commits.forEach(function (c) {
                var tr = document.createElement('tr');
                [c.short, c.date, c.author, c.subject].forEach(function (v) {
                    var td = document.createElement('td');
                    td.textContent = v;
                    tr.appendChild(td);
                });
                body.appendChild(tr);
            });
        });
    }

    function loadInfo() {
        return api('GET', '/api/system/info').then(function (i) {
            if (!i.success) { return i; }
            text('sysHost', i.host);
            text('sysPid', 'PID ' + i.pid + ', started ' + new Date(i.started).toLocaleString());
            text('sysUptime', duration(i.uptimeSec));
            text('sysVersions', 'PowerShell ' + i.powershell + ', Pode ' + i.pode);
            var mode = el('sysMode');
            if (i.supervised) {
                mode.textContent = 'Full restart (started by start-server.ps1)';
                mode.className = '';
            } else {
                mode.textContent = 'Reload only. Start the server with start-server.ps1 for a full restart.';
                mode.className = 'sys-warn';
            }
            return i;
        });
    }

    function refreshAll() {
        return Promise.all([loadInfo(), loadStatus(), loadLog()]);
    }

    function runGit(label, url, body) {
        setBusy(true);
        say(label + '...', false);
        show('Running ' + label.toLowerCase() + '...');
        return api('POST', url, body).then(function (r) {
            show(r.output || r.error);
            if (r.success) {
                say(label + ' done' + (r.restartNeeded ? '. Restart the server to run the new code.' : ''), false);
            } else {
                say(label + ' failed', true);
            }
            setBusy(false);
            return refreshAll();
        });
    }

    // After a restart: wait for the server to go away (process restart) and come back.
    function waitForServer(oldPid, mode) {
        var started = Date.now();
        var wentDown = false;
        function poll() {
            api('GET', '/api/system/info').then(function (i) {
                var back = i.success && (mode === 'reload' ? (wentDown || Date.now() - started > 3000) : i.pid !== oldPid);
                if (!i.success) { wentDown = true; }
                if (back) {
                    say('Server is back up', false);
                    setBusy(false);
                    refreshAll();
                } else if (Date.now() - started > 90000) {
                    say('The server has not come back after 90 s. Check the server console.', true);
                    setBusy(false);
                } else {
                    setTimeout(poll, 1500);
                }
            });
        }
        setTimeout(poll, 1500);
    }

    el('sysRefresh').addEventListener('click', function () { say('', false); refreshAll(); });

    el('sysFetch').addEventListener('click', function () {
        runGit('Fetch', '/api/system/git/fetch', {});
    });

    el('sysPull').addEventListener('click', function () {
        var s = lastStatus || {};
        confirmBox('Pull new code?',
            'Pull ' + (s.upstream || 'the remote branch') + ' into ' + (s.branch || 'this branch') + '. The running server keeps the old code until you restart it.',
            'Pull', false).then(function (ok) {
            if (ok) { runGit('Pull', '/api/system/git/pull', { confirm: 'pull' }); }
        });
    });

    el('sysSwitch').addEventListener('click', function () {
        var branch = el('sysBranchPick').value;
        if (!branch) { return; }
        if (lastStatus && branch === lastStatus.branch) { say('Already on ' + branch, false); return; }
        confirmBox('Switch branch?',
            'Switch the server code from ' + ((lastStatus && lastStatus.branch) || 'the current branch') + ' to ' + branch + '. The running server keeps the old code until you restart it.',
            'Switch to ' + branch, false).then(function (ok) {
            if (ok) { runGit('Switch', '/api/system/git/switch', { confirm: 'switch', branch: branch }); }
        });
    });

    el('sysRestart').addEventListener('click', function () {
        confirmBox('Restart the server?',
            'Every page loses its connection for a few seconds, and the FMS link reconnects. Do not do this during a match.',
            'Restart', true).then(function (ok) {
            if (!ok) { return; }
            setBusy(true);
            api('GET', '/api/system/info').then(function (before) {
                api('POST', '/api/system/restart', { confirm: 'restart' }).then(function (r) {
                    if (!r.success && !r.offline) {
                        say(r.error || 'Restart failed', true);
                        setBusy(false);
                        return;
                    }
                    say((r.message || 'Restarting') + '...', false);
                    waitForServer(before.pid, r.mode || 'process');
                });
            });
        });
    });

    el('sysShutdown').addEventListener('click', function () {
        confirmBox('Shut down the server?',
            'Every page and display stops working. It cannot be started again from this page; someone has to start it at the server.',
            'Shut down', true).then(function (ok) {
            if (!ok) { return; }
            setBusy(true);
            api('POST', '/api/system/shutdown', { confirm: 'shutdown' }).then(function (r) {
                if (!r.success && !r.offline) {
                    say(r.error || 'Shut down failed', true);
                    setBusy(false);
                    return;
                }
                say('Server is shut down. Start it again at the server console.', true);
            });
        });
    });

    refreshAll();
})();
