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

    // "Stable: Test2220 (team repo)" when sources.json gives the source a channel.
    function sourceName(x) { return (x.channel ? x.channel + ': ' : '') + x.label; }

    function sourceById(s, id) {
        return (s.sources || []).filter(function (x) { return x.id === id; })[0] || null;
    }

    function option(sel, value, label) {
        var o = document.createElement('option');
        o.value = value;
        o.textContent = label;
        sel.appendChild(o);
    }

    // Source picker: the sources from sources.json, any other git remote, and the local branches.
    function fillSources(s) {
        var pick = el('sysSourcePick');
        var keep = pick.value;
        pick.innerHTML = '';
        var known = [];
        (s.sources || []).forEach(function (x) {
            option(pick, 'src:' + x.id, sourceName(x) + (x.remote ? '' : ' (not added yet)'));
            if (x.remote) { known.push(x.remote); }
        });
        (s.remotes || []).forEach(function (r) {
            if (known.indexOf(r) < 0) { option(pick, 'remote:' + r, 'Remote ' + r); }
        });
        option(pick, 'local', 'On this server (local branches)');
        var want = keep;
        if (!want || !Array.prototype.some.call(pick.options, function (o) { return o.value === want; })) {
            want = s.currentSource ? 'src:' + s.currentSource : (s.currentRemote ? 'remote:' + s.currentRemote : 'local');
        }
        pick.value = want;
        fillBranches();
    }

    // Branch picker for the chosen source. Values are what /git/switch expects:
    // "remote/branch" for a source's branch, or a local branch name.
    function fillBranches() {
        var s = lastStatus;
        if (!s) { return; }
        var pick = el('sysBranchPick');
        var keep = pick.value;
        var srcVal = el('sysSourcePick').value;
        pick.innerHTML = '';
        var addBtn = el('sysAddSource');
        addBtn.hidden = true;
        var remote = null;
        if (srcVal.indexOf('src:') === 0) {
            var x = sourceById(s, srcVal.slice(4));
            if (x && !x.remote) {
                addBtn.hidden = false;
                option(pick, '', 'Add this source first');
                pick.disabled = true;
                el('sysSwitch').disabled = true;
                return;
            }
            remote = x.remote;
        } else if (srcVal.indexOf('remote:') === 0) {
            remote = srcVal.slice(7);
        }
        pick.disabled = false;
        if (!busy) { el('sysSwitch').disabled = false; }
        if (remote) {
            (s.branches.remote || []).forEach(function (r) {
                if (r.indexOf(remote + '/') !== 0) { return; }
                option(pick, r, r.slice(remote.length + 1) + (r === s.upstream ? ' (current)' : ''));
            });
            if (!pick.options.length) { option(pick, '', 'No branches yet, press Fetch'); pick.disabled = true; }
        } else {
            var tracking = s.branches.tracking || {};
            (s.branches.local || []).forEach(function (n) {
                option(pick, n, n + (n === s.branch ? ' (current)' : '') + (tracking[n] ? ', tracks ' + tracking[n] : ''));
            });
        }
        var cur = remote ? s.upstream : s.branch;
        function has(v) { return Array.prototype.some.call(pick.options, function (o) { return o.value === v; }); }
        // Keep the operator's pick, else the current branch, else the source's alpha branch.
        var want = has(keep) ? keep : (has(cur) ? cur : (remote && has(remote + '/alpha') ? remote + '/alpha' : ''));
        if (want) { pick.value = want; }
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

            var src = el('sysSource');
            var cur = sourceById(s, s.currentSource);
            src.textContent = cur ? sourceName(cur) : (s.currentRemote ? 'Remote ' + s.currentRemote : 'None (local branch only)');
            fillSources(s);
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
                mode.textContent = 'Full restart (started by ' + (i.service ? 'the system service' : 'start-server.ps1') + ')';
                mode.className = '';
            } else {
                mode.textContent = 'Reload only. Start the server with start-server.ps1 for a full restart.';
                mode.className = 'sys-warn';
            }
            return i;
        });
    }

    var lastService = null;

    function loadService() {
        return api('GET', '/api/system/service').then(function (v) {
            var state = el('sysSvcState');
            var unit = el('sysSvcUnit');
            var btn = el('sysSvcInstall');
            var toggle = el('sysSvcToggle');
            var remove = el('sysSvcUninstall');
            lastService = v.success ? v : null;
            toggle.hidden = remove.hidden = !(v.success && v.canInstall && v.installed);
            state.className = '';
            unit.className = '';
            if (!v.success) {
                state.textContent = v.error || 'Unavailable';
                state.className = 'sys-warn';
                unit.textContent = '';
                btn.disabled = true;
                return;
            }
            if (!v.canInstall) {
                state.textContent = v.blocker;
                state.className = 'sys-warn';
                unit.textContent = v.installed ? v.unitPath : 'Not installed';
                btn.disabled = true;
                return;
            }
            if (!v.installed) {
                state.textContent = 'Not installed';
                state.className = 'sys-warn';
                unit.textContent = 'Not installed';
                btn.textContent = 'Install service';
            } else {
                var parts = [v.enabled === 'enabled' ? 'Starts at boot' : 'Not enabled (' + (v.enabled || 'unknown') + ')',
                    v.active === 'active' ? 'running' : (v.active || 'unknown')];
                state.textContent = parts.join(', ') + (v.underService ? ', this server runs under it' : ', this server was started some other way');
                if (v.enabled !== 'enabled' || !v.underService) { state.className = 'sys-warn'; }
                unit.textContent = v.unitPath + (v.upToDate ? '' : ' (different from this version of the repo)');
                if (!v.upToDate) { unit.className = 'sys-warn'; }
                btn.textContent = v.underService ? 'Update service' : 'Install service';
                toggle.textContent = v.enabled === 'enabled' ? 'Disable at boot' : 'Enable at boot';
            }
            if (!busy) { btn.disabled = toggle.disabled = remove.disabled = false; }
        });
    }

    function refreshAll() {
        return Promise.all([loadInfo(), loadStatus(), loadLog(), loadService()]);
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
    // Back up once /info answers with a new boot id: a full restart and a reload in place both make one.
    function waitForServer(oldBoot) {
        var started = Date.now();
        function poll() {
            api('GET', '/api/system/info').then(function (i) {
                var back = i.success && i.bootId !== oldBoot;
                if (back) {
                    // Reload so the menu, page and scripts come from the restarted server.
                    say('Server is back up, reloading the page...', false);
                    window.location.reload();
                } else if (Date.now() - started > 90000) {
                    say('The server has not come back after 90 s. Check the server console. If HTTPS was just turned on or off, open this page again at its new address.', true);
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

    el('sysSourcePick').addEventListener('change', fillBranches);

    el('sysSwitch').addEventListener('click', function () {
        var branch = el('sysBranchPick').value;
        if (!branch || !lastStatus) { return; }
        if (branch === lastStatus.branch || branch === lastStatus.upstream) { say('Already on ' + branch, false); return; }
        var srcSel = el('sysSourcePick');
        var srcLabel = srcSel.options[srcSel.selectedIndex].textContent;
        confirmBox('Switch the server code?',
            'Switch from ' + (lastStatus.upstream || lastStatus.branch) + ' to ' + branch + ' (' + srcLabel + '). The running server keeps the old code until you restart it.',
            'Switch', false).then(function (ok) {
            if (ok) { runGit('Switch', '/api/system/git/switch', { confirm: 'switch', branch: branch }); }
        });
    });

    el('sysAddSource').addEventListener('click', function () {
        var x = sourceById(lastStatus || {}, el('sysSourcePick').value.slice(4));
        if (!x) { return; }
        confirmBox('Add ' + sourceName(x) + '?',
            'Add ' + x.url + ' as a git remote on the server and fetch its branches. Nothing is switched yet.',
            'Add source', false).then(function (ok) {
            if (ok) { runGit('Add source', '/api/system/git/source', { confirm: 'source', id: x.id }); }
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
                    waitForServer(before.bootId);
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

    el('sysSvcInstall').addEventListener('click', function () {
        var v = lastService || {};
        var handover = !v.underService;
        confirmBox(handover ? 'Install the system service?' : 'Update the system service?',
            handover
                ? 'Writes ' + (v.unitPath || 'the unit file') + ' and enables it so the server starts at boot. This server then shuts down and the service starts it again in about 5 s. Every page loses its connection meanwhile. Do not do this during a match.'
                : 'Rewrites ' + (v.unitPath || 'the unit file') + ' from this version of the repo. The change applies at the next restart.',
            handover ? 'Install' : 'Update', handover).then(function (ok) {
            if (!ok) { return; }
            setBusy(true);
            say('Installing the service...', false);
            api('GET', '/api/system/info').then(function (before) {
                api('POST', '/api/system/service/install', { confirm: 'service' }).then(function (r) {
                    show(r.output || r.error);
                    if (!r.success && !r.offline) {
                        say(r.error || 'Install failed', true);
                        setBusy(false);
                        refreshAll();
                        return;
                    }
                    say((r.message || 'Service installed') + (r.handover ? '..' : ''), false);
                    if (r.handover) {
                        waitForServer(before.bootId);
                    } else {
                        setBusy(false);
                        refreshAll();
                    }
                });
            });
        });
    });

    function runService(label, url, body) {
        setBusy(true);
        say(label + '...', false);
        return api('POST', url, body).then(function (r) {
            show(r.output || r.error);
            if (r.success) { say(r.message || label + ' done', false); } else { say(r.error || label + ' failed', true); }
            setBusy(false);
            return refreshAll();
        });
    }

    el('sysSvcToggle').addEventListener('click', function () {
        var v = lastService || {};
        if (v.enabled === 'enabled') {
            confirmBox('Stop the server starting at boot?',
                'Disables wz-server.service. The server keeps running now, but after the container reboots someone has to start it at the console.',
                'Disable', false).then(function (ok) {
                if (ok) { runService('Disable', '/api/system/service/disable', { confirm: 'service-disable' }); }
            });
        } else {
            runService('Enable', '/api/system/service/enable', { confirm: 'service-enable' });
        }
    });

    el('sysSvcUninstall').addEventListener('click', function () {
        var v = lastService || {};
        confirmBox('Uninstall the system service?',
            'Disables wz-server.service and deletes ' + (v.unitPath || 'its unit file') + '.' + (v.underService
                ? ' This server runs under the service, so it shuts down too. Start it again at the console with start-server.ps1. Do not do this during a match.'
                : ' The running server keeps running.'),
            'Uninstall', true).then(function (ok) {
            if (!ok) { return; }
            setBusy(true);
            say('Uninstalling the service...', false);
            api('POST', '/api/system/service/uninstall', { confirm: 'service-uninstall' }).then(function (r) {
                show(r.output || r.error);
                if (!r.success && !r.offline) {
                    say(r.error || 'Uninstall failed', true);
                    setBusy(false);
                    refreshAll();
                    return;
                }
                if (r.stopping || r.offline) {
                    say(r.message || 'Service uninstalled. The server is shut down; start it again at the console.', true);
                    return;
                }
                say(r.message || 'Service uninstalled', false);
                setBusy(false);
                refreshAll();
            });
        });
    });

    refreshAll();
})();
