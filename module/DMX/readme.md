# DMX module

Controls DMX light fixtures over the network, through an Ethernet-to-DMX node (also called a
gateway), such as the ENTTEC Open DMX Ethernet (ODE). The server sends **Art-Net** or
**sACN (E1.31)**, so any node that takes one of them should work. Nothing extra is installed.

USB adapters, such as the Open DMX USB, are not supported.

## Setup

1. Connect the node to the same network as this server, and the lights to the node.
2. Open **Field > DMX Lights** (`/dmx`). Under **Ethernet-to-DMX node**, press **Find nodes**, then
   **Use** next to the node, then **Save**. If it is not found, type its address.
   Give the node a fixed address, so it does not change during the event.
3. Check **Universe of output 1** against the node's own settings. Most Art-Net nodes start at 0.
4. Press **Add fixture** for each light. Enter the DMX address set on the light, and its channels
   in the order the fixture's manual lists them for the mode it is set to.
5. Set a look with the color boxes and sliders, and save it as a scene.

Sending is off until step 2 is saved. No match data drives these lights.

## How it behaves

- **Master and Blackout** act on a fixture's dimmer. A fixture without a dimmer is dimmed by its
  color channels. Other channels, such as strobe or pan, are left alone.
- **Scenes** hold every channel of every fixture. A fixture added later is not in older scenes and
  keeps its look when they run; press **Update** on the scene to include it.
- **When the server starts**, the lights go to the start scene, or off if none is chosen.
- **When the server stops**, or sending is turned off, most nodes hold the last look. Use Blackout first.
- The server sends 40 times a second while levels change, and 5 times a second otherwise.
- One node address is used. Its outputs 1 to 8 are consecutive universes.

## If the lights do not react

| Status on the page | Try this |
|---|---|
| Not sending | Turn on **Send to the node** and press Save. |
| does not answer | Check the node's power, cable and address. Nodes that only take sACN never answer; choose sACN. |
| node answers | The network is fine. Check the universe, the light's DMX address and mode, Blackout and Master. |
| Sending to (sACN) | sACN has no answer to check. If the server has two networks, enter the node's address, because multicast leaves by one of them only. |

## API

| Method | Path | Body |
|---|---|---|
| GET | `/api/dmx/state` | |
| POST | `/api/dmx/scene/recall` | `{ name }` or `{ id }`, optional `fade` in seconds |
| POST | `/api/dmx/levels` | `{ fixtures: [{ id, levels: [0-255, ...] }], fade }` |
| POST | `/api/dmx/master` | `{ master: 0-100, blackout: true or false }`, either or both |
| POST | `/api/dmx/scene`, `/scene/remove` | `{ id, name, fade }` saves the current look, `{ id }` removes |
| POST | `/api/dmx/fixture`, `/fixture/remove` | `{ id, name, output, address, channels }`, `{ id }` |
| POST | `/api/dmx/settings`, `/find` | see `routes.ps1` |

```bash
curl -X POST http://SERVER/api/dmx/scene/recall -H "Content-Type: application/json" -d '{"name":"House open"}'
```

## Files

Settings, fixtures and scenes are in `data/dmx.json` (gitignored). `DmxEngine.cs` does the
sending and is compiled when the server starts. A change to it needs a full restart, not a
reload in place.
