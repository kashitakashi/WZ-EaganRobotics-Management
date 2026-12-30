// Stack Lights page (/arena/stack): each button sets one relay on a stack light controller
// through POST /api/arena/Stack/test (module/Stacklight/api/TestLights.ps1).
// The score matrix on the page is filled by scorekeeper.js.

// Button ids are <stack>p<relay><state>, e.g. Bluep1on, redp3Blink, centerp8off.
async function setstack(id) {
    const msg = document.getElementById('stackMsg');
    const say = (text, isError) => {
        msg.textContent = text;
        msg.classList.toggle('error', isError);
        msg.classList.toggle('ok', !isError);
    };
    const match = /^(blue|red|center)p([1-8])(on|blink|off)$/i.exec(id);
    if (!match) { say('Unknown button ' + id, true); return; }

    const button = document.getElementById(id);
    button.disabled = true;
    try {
        const res = await fetch('/api/arena/Stack/test', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
            body: JSON.stringify({ stack: match[1].toLowerCase(), relay: Number(match[2]), state: match[3].toLowerCase() })
        });
        const data = await res.json().catch(() => ({}));
        if (res.ok && data.success) say(data.message, false);
        else say(data.error || ('Could not set the light (' + res.status + ')'), true);
    } catch (e) {
        say('Could not reach the server: ' + e.message, true);
    } finally {
        button.disabled = false;
    }
}
