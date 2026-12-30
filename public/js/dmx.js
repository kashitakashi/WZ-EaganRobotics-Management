// DMX Lights page (/dmx). Talks to this server's /api/dmx routes; the server talks to the node.
(function () {
    'use strict';

    var TYPES = [
        ['Dimmer', 'dimmer'],
        ['RGB', 'red, green, blue'],
        ['RGBW', 'red, green, blue, white'],
        ['Dimmer + RGB', 'dimmer, red, green, blue'],
        ['Dimmer + RGBW', 'dimmer, red, green, blue, white'],
        ['Dimmer + RGB + strobe', 'dimmer, red, green, blue, strobe'],
        ['RGBWA + UV', 'red, green, blue, white, amber, uv'],
        ['Other (type the channels below)', '']
    ];
    var COLORS = ['red', 'green', 'blue', 'white', 'warm white', 'cool white', 'amber', 'uv', 'lime', 'cyan', 'magenta', 'yellow'];
    var ALL = [
        ['Red', '#ff0000'], ['Blue', '#0000ff'], ['Green', '#00ff00'], ['Amber', '#ff9000'],
        ['Purple', '#a000ff'], ['White', '#ffffff'], ['Off', '#000000']
    ];

    var state = null;
    var cards = {};          // fixture id -> { shape, refresh }
    var cardOrder = '';
    var settingsDirty = false;
    var editing = null;
    var touched = {};        // control key -> time of the last local change

    function el(id) { return document.getElementById(id); }

    function make(tag, cls, text) {
        var n = document.createElement(tag);
        if (cls) { n.className = cls; }
        if (text !== undefined) { n.textContent = text; }
        return n;
    }

    function button(cls, text, onClick) {
        var b = make('button', cls, text);
        b.type = 'button';
        b.addEventListener('click', onClick);
        return b;
    }

    function say(text, isError) {
        el('dmxMsg').textContent = text;
        el('dmxMsg').className = 'sys-msg dmx-msg ' + (isError ? 'error' : 'ok');
    }

    function api(method, url, body) {
        var opts = { method: method, headers: {} };
        if (body !== undefined) {
            opts.headers['Content-Type'] = 'application/json';
            opts.body = JSON.stringify(body);
        }
        return fetch('/api/dmx/' + url, opts).then(function (res) {
            return res.json().catch(function () { return { success: false, error: 'HTTP ' + res.status }; });
        }).catch(function (err) {
            return { success: false, error: 'Server did not answer: ' + err.message };
        });
    }

    // Runs a change, shows the result and reloads the page's data.
    function change(url, body, done) {
        return api('POST', url, body).then(function (r) {
            if (!r.success) { say(r.error, true); } else if (done) { say(typeof done === 'function' ? done(r) : done); }
            return load().then(function () { return r; });
        });
    }

    // While a slider moves, only the newest value is sent, one request at a time.
    var queue = {}, busy = {};
    function sendLatest(key, url, body) {
        touched[key] = Date.now();
        queue[key] = { url: url, body: body };
        if (busy[key]) { return; }
        busy[key] = true;
        (function next() {
            var job = queue[key];
            if (!job) { busy[key] = false; return; }
            delete queue[key];
            api('POST', job.url, job.body).then(function (r) {
                touched[key] = Date.now();
                if (!r.success) { say(r.error, true); }
                setTimeout(next, 40);
            });
        })();
    }
    function isTouched(key) { return busy[key] || Date.now() - (touched[key] || 0) < 1500; }

    function hex(v) { return ('0' + v.toString(16)).slice(-2); }

    // Levels for a color on a fixture. A plain white uses the white channel too.
    function colorLevels(f, color, keepDimmer) {
        var rgb = { red: parseInt(color.slice(1, 3), 16), green: parseInt(color.slice(3, 5), 16), blue: parseInt(color.slice(5, 7), 16) };
        var brightest = Math.max(rgb.red, rgb.green, rgb.blue);
        var grey = rgb.red === rgb.green && rgb.green === rgb.blue;
        var hasRgb = f.channels.indexOf('red') >= 0;
        return f.channels.map(function (c, i) {
            if (rgb[c] !== undefined) { return rgb[c]; }
            if (c === 'dimmer') { return keepDimmer && f.levels[i] > 0 ? f.levels[i] : (brightest ? 255 : 0); }
            if (c.indexOf('white') >= 0) { return grey || !hasRgb ? brightest : 0; }
            if (COLORS.indexOf(c) >= 0) { return 0; }
            return f.levels[i];
        });
    }

    // ---------------------------------------------------------- fixtures
    function sendFixture(f) { sendLatest('f' + f.id, 'levels', { fixtures: [{ id: f.id, levels: f.levels }] }); }

    function buildCard(f) {
        var card = make('article', 'card dmx-fixture');
        var current = f;
        var head = make('header');
        var title = make('div');
        title.appendChild(make('strong', '', f.name));
        var last = f.address + f.channels.length - 1;
        title.appendChild(make('span', 'note', (last > f.address ? 'Channels ' + f.address + '-' + last : 'Channel ' + f.address) + ', output ' + f.output));
        head.appendChild(title);

        var picker = null;
        if (['red', 'green', 'blue'].every(function (c) { return f.channels.indexOf(c) >= 0; })) {
            picker = make('input');
            picker.type = 'color';
            picker.setAttribute('aria-label', 'Color of ' + f.name);
            picker.addEventListener('input', function () {
                current.levels = colorLevels(current, picker.value, true);
                show();
                sendFixture(current);
            });
            head.appendChild(picker);
        }
        head.appendChild(button('btn btn-ghost', 'Edit', function () { openFixture(current); }));
        card.appendChild(head);

        var rows = f.channels.map(function (c, i) {
            var row = make('div', 'dmx-slider');
            var id = 'lv-' + f.id + '-' + i;
            var label = make('label', '', c);
            label.htmlFor = id;
            var input = make('input');
            input.type = 'range'; input.min = 0; input.max = 255; input.id = id;
            var out = make('output');
            input.addEventListener('input', function () {
                current.levels[i] = Number(input.value);
                show();
                sendFixture(current);
            });
            row.appendChild(label); row.appendChild(input); row.appendChild(out);
            card.appendChild(row);
            return { input: input, out: out };
        });

        function show() {
            rows.forEach(function (r, i) { r.input.value = current.levels[i]; r.out.textContent = current.levels[i]; });
            if (picker) {
                picker.value = '#' + ['red', 'green', 'blue'].map(function (c) { return hex(current.levels[f.channels.indexOf(c)]); }).join('');
            }
        }
        show();
        return {
            node: card,
            refresh: function (next) {
                if (isTouched('f' + f.id)) { next.levels = current.levels; }
                current = next;
                show();
            }
        };
    }

    function shape(f) { return [f.id, f.name, f.output, f.address, f.channels.join()].join('|'); }

    function showFixtures() {
        var box = el('dmxFixtures');
        state.fixtures.sort(function (a, b) { return a.output - b.output || a.address - b.address; });
        var order = state.fixtures.map(shape).join('\n');
        if (order !== cardOrder || !box.firstChild) {
            cardOrder = order;
            cards = {};
            box.textContent = '';
            state.fixtures.forEach(function (f) {
                cards[f.id] = buildCard(f);
                box.appendChild(cards[f.id].node);
            });
            if (!state.fixtures.length) { box.appendChild(make('p', 'note', 'No fixtures yet. Press Add fixture and enter the address set on the light.')); }
            return;
        }
        state.fixtures.forEach(function (f) { cards[f.id].refresh(f); });
    }

    function parseChannels() {
        return el('fixChannels').value.split(',').map(function (c) { return c.trim().toLowerCase(); }).filter(Boolean);
    }

    function showEnd() {
        var n = parseChannels().length, a = Number(el('fixAddress').value);
        el('fixEnd').textContent = n && a ? n + (n === 1 ? ' channel, ' : ' channels, ') + a + ' to ' + (a + n - 1) : '';
    }

    // First free address after the last fixture on an output
    function nextAddress(output) {
        var next = 1;
        state.fixtures.forEach(function (f) { if (f.output === output) { next = Math.max(next, f.address + f.channels.length); } });
        return next <= 512 ? next : '';
    }

    function openFixture(f) {
        editing = f;
        var text = f ? f.channels.join(', ') : TYPES[3][1];
        var known = TYPES.filter(function (t) { return t[1] === text; })[0];
        el('fixTitle').textContent = f ? 'Edit fixture' : 'Add fixture';
        el('fixName').value = f ? f.name : '';
        el('fixOutput').value = f ? f.output : 1;
        el('fixAddress').value = f ? f.address : nextAddress(1);
        el('fixChannels').value = text;
        el('fixType').value = known ? known[1] : '';
        el('fixRemove').hidden = !f;
        el('fixError').textContent = '';
        showEnd();
        el('fixDialog').showModal();
    }

    function ask(title, text, okText) {
        el('askTitle').textContent = title;
        el('askText').textContent = text;
        el('askOk').textContent = okText;
        var dialog = el('askDialog');
        dialog.returnValue = '';
        dialog.showModal();
        return new Promise(function (resolve) {
            dialog.addEventListener('close', function () { resolve(dialog.returnValue === 'ok'); }, { once: true });
        });
    }

    // ------------------------------------------------------------ scenes
    var scenesShown = null;
    function showScenes() {
        var key = JSON.stringify(state.scenes);
        if (key === scenesShown) { return; }
        scenesShown = key;
        var box = el('dmxScenes');
        box.textContent = '';
        if (!state.scenes.length) { box.appendChild(make('p', 'note', 'No scenes yet. Set the lights how you want them, then save the look below.')); }
        state.scenes.forEach(function (s) {
            var row = make('div', 'dmx-scene');
            var go = button('btn', s.name, function () {
                touched = {};
                change('scene/recall', { id: s.id }, 'Scene: ' + s.name);
            });
            go.appendChild(make('small', '', s.fade ? s.fade + ' s fade' : 'no fade'));
            row.appendChild(go);
            row.appendChild(button('btn btn-ghost', 'Update', function () {
                ask('Replace this scene?', s.name + ' will be saved again with the lights as they are now.', 'Replace').then(function (ok) {
                    if (ok) { change('scene', { id: s.id, name: s.name, fade: s.fade }, 'Updated ' + s.name); }
                });
            }));
            row.appendChild(button('btn btn-ghost', 'Delete', function () {
                ask('Delete this scene?', s.name + ' will be deleted. The lights do not change.', 'Delete').then(function (ok) {
                    if (ok) { change('scene/remove', { id: s.id }, 'Deleted ' + s.name); }
                });
            }));
            box.appendChild(row);
        });
        var pick = el('setScene'), was = pick.value;
        pick.textContent = '';
        pick.appendChild(new Option('All lights off', ''));
        state.scenes.forEach(function (s) { pick.appendChild(new Option(s.name, s.id)); });
        pick.value = settingsDirty && state.scenes.some(function (s) { return s.id === was; }) ? was : state.settings.startScene;
    }

    // ---------------------------------------------------------- settings
    function showProtocol() {
        var sacn = el('setProtocol').value === 'sacn';
        el('setPriorityRow').hidden = !sacn;
        el('setUniverse').min = sacn ? 1 : 0;
        el('setAddressNote').textContent = sacn
            ? 'Leave the address empty to send by multicast, which is the usual way for sACN.'
            : 'Press Find nodes if you do not know the address. The node must be on the same network as this server.';
    }

    function showSettings() {
        if (settingsDirty) { return; }
        var s = state.settings;
        el('setEnabled').checked = s.enabled;
        el('setProtocol').value = s.protocol;
        el('setAddress').value = s.address;
        el('setUniverse').value = s.startUniverse;
        el('setPriority').value = s.priority;
        el('setScene').value = s.startScene;
        showProtocol();
    }

    function showNodes() {
        var box = el('dmxNodes');
        box.textContent = '';
        if (!state.nodes.length) { return; }
        var table = make('table', 'data-table');
        var head = table.createTHead().insertRow();
        ['Node', 'Address', 'DMX output universes', ''].forEach(function (t) { head.appendChild(make('th', '', t)); });
        var body = table.createTBody();
        state.nodes.forEach(function (n) {
            var row = body.insertRow();
            row.insertCell().textContent = n.name || 'Unnamed node';
            row.insertCell().textContent = n.ip;
            row.insertCell().textContent = n.universes.join(', ') || 'none';
            row.insertCell().appendChild(button('btn btn-ghost', 'Use', function () {
                settingsDirty = true;
                el('setProtocol').value = 'artnet';
                el('setAddress').value = n.ip;
                if (n.universes.length) { el('setUniverse').value = n.universes[0]; }
                el('setEnabled').checked = true;
                showProtocol();
                say('Filled in ' + n.ip + '. Press Save to start sending.');
            }));
        });
        box.appendChild(table);
    }

    function showStatus() {
        var s = state.settings, pill = el('dmxStatus'), text, cls;
        var to = s.address || 'multicast';
        if (!s.enabled) { text = 'Not sending. Set up the node below'; cls = 'warn'; }
        else if (state.error) { text = 'Cannot send: ' + state.error; cls = 'bad'; }
        else if (state.answered) { text = 'Sending to ' + to + ', node answers'; cls = 'on'; }
        // sACN nodes and broadcast give no answer that could be checked
        else if (s.protocol === 'sacn' || /\.255$/.test(s.address)) { text = 'Sending to ' + to; cls = 'on'; }
        else { text = 'Sending, but ' + to + ' does not answer'; cls = 'warn'; }
        pill.textContent = text;
        pill.className = 'dmx-status ' + cls;
    }

    function load() {
        return api('GET', 'state').then(function (r) {
            if (!r.success) {
                el('dmxStatus').textContent = 'No data';
                el('dmxStatus').className = 'dmx-status bad';
                say(r.error, true);
                return;
            }
            state = r;
            showStatus();
            showFixtures();
            showScenes();
            showSettings();
            showNodes();
            if (!isTouched('master')) {
                el('dmxMaster').value = r.master;
                el('dmxMasterValue').textContent = r.master + '%';
            }
            el('dmxBlackout').setAttribute('aria-pressed', r.blackout ? 'true' : 'false');
            el('dmxBlackout').textContent = r.blackout ? 'Blackout is on. Press to bring the lights back' : 'Blackout';
        });
    }

    // ------------------------------------------------------------- setup
    ALL.forEach(function (c) {
        var b = button('', c[0], function () {
            if (!state || !state.fixtures.length) { say('Add a fixture first', true); return; }
            touched = {};
            change('levels', {
                fade: 0.3,
                fixtures: state.fixtures.map(function (f) { return { id: f.id, levels: colorLevels(f, c[1], false) }; })
            });
        });
        b.style.setProperty('--c', c[1]);
        el('dmxAll').appendChild(b);
    });

    el('dmxMaster').addEventListener('input', function () {
        el('dmxMasterValue').textContent = this.value + '%';
        sendLatest('master', 'master', { master: Number(this.value) });
    });
    el('dmxBlackout').addEventListener('click', function () {
        change('master', { blackout: this.getAttribute('aria-pressed') !== 'true' });
    });

    el('dmxSceneForm').addEventListener('submit', function (e) {
        e.preventDefault();
        var name = el('dmxSceneName').value;
        change('scene', { name: name, fade: el('dmxSceneFade').value }, 'Saved ' + name).then(function (r) {
            if (r.success) { el('dmxSceneName').value = ''; }
        });
    });

    TYPES.forEach(function (t) { el('fixType').appendChild(new Option(t[0], t[1])); });
    el('fixType').addEventListener('change', function () {
        if (this.value) { el('fixChannels').value = this.value; } else { el('fixChannels').focus(); }
        showEnd();
    });
    el('fixChannels').addEventListener('input', function () { el('fixType').value = ''; showEnd(); });
    el('fixAddress').addEventListener('input', showEnd);
    el('fixOutput').addEventListener('change', function () {
        if (!editing) { el('fixAddress').value = nextAddress(Number(this.value)); showEnd(); }
    });
    el('dmxAdd').addEventListener('click', function () { if (state) { openFixture(null); } });
    el('fixCancel').addEventListener('click', function () { el('fixDialog').close(); });
    el('fixForm').addEventListener('submit', function (e) {
        e.preventDefault();
        var body = {
            name: el('fixName').value, output: el('fixOutput').value,
            address: el('fixAddress').value, channels: parseChannels()
        };
        if (editing) { body.id = editing.id; }
        api('POST', 'fixture', body).then(function (r) {
            if (!r.success) { el('fixError').textContent = r.error; return; }
            el('fixDialog').close();
            say('Saved ' + body.name + (r.scenesChanged ? '. Its channels changed, so it was taken out of ' + r.scenesChanged + ' saved scene(s)' : ''));
            load();
        });
    });
    el('fixRemove').addEventListener('click', function () {
        var f = editing;
        el('fixDialog').close();
        ask('Remove this fixture?', f.name + ' will go dark and be taken out of every scene.', 'Remove').then(function (ok) {
            if (ok) { change('fixture/remove', { id: f.id }, 'Removed ' + f.name); }
        });
    });

    el('dmxSettings').addEventListener('input', function () { settingsDirty = true; });
    el('setProtocol').addEventListener('change', function () {
        // Art-Net counts universes from 0, sACN from 1
        var u = Number(el('setUniverse').value);
        if (this.value === 'sacn' && u === 0) { el('setUniverse').value = 1; }
        if (this.value === 'artnet' && u === 1) { el('setUniverse').value = 0; }
        showProtocol();
    });
    el('dmxSettings').addEventListener('submit', function (e) {
        e.preventDefault();
        api('POST', 'settings', {
            enabled: el('setEnabled').checked, protocol: el('setProtocol').value, address: el('setAddress').value,
            startUniverse: el('setUniverse').value, priority: el('setPriority').value, startScene: el('setScene').value
        }).then(function (r) {
            if (!r.success) { say(r.error, true); return; }
            settingsDirty = false;
            say('Node settings saved');
            load();
        });
    });
    el('setFind').addEventListener('click', function () {
        say('Looking for Art-Net nodes...');
        api('POST', 'find').then(function (r) {
            if (!r.success) { say(r.error, true); return; }
            setTimeout(function () {
                load().then(function () {
                    if (!state) { return; }
                    if (state.nodes.length) { say('Found ' + state.nodes.length + (state.nodes.length === 1 ? ' node' : ' nodes')); }
                    else { say('No Art-Net node answered. Check that it has power and is on the same network, or type its address', true); }
                });
            }, 3500);
        });
    });

    load();
    setInterval(function () { if (!document.hidden) { load(); } }, 2000);
})();
