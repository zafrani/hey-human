<p align="center"><img src="assets/logo.jpg" alt="Hey Human logo" width="160"></p>

# Hey Human

"Hey, human!" — let your AI agents get your attention with sound. Hey Human is a tiny server for
your Mac: an agent sends one HTTP request, and your Mac plays a chime or speaks a
message aloud — "done", "something broke", "I need your answer".

## TL;DR

**1. Install** on the Mac that should make the sounds:

```bash
curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash
```

**2. Paste** the block the installer prints into your agent's instructions.

**3. Done.** Your agent now calls you when it finishes, fails, or needs an answer:

```bash
heyhuman done  "Claude Code: login refactor" "The refactor is finished"
heyhuman error "Claude Code: login refactor" "The tests are failing"
heyhuman input "Claude Code: login refactor" "I need you to pick a port"
```

Missed one? Click the speech bubble in the menu bar. Try it yourself: `curl localhost:7777/notify`

## What it does

- Works for agents on the same Mac and on other computers on your network.
- Different sounds for different situations, and you can add your own.
- Can read a message aloud using the Mac's built-in voice.
- A speech-bubble icon in the menu bar keeps a list of every alert — who sent it, from which
  computer and folder, and what it said — so you can catch up on what you missed.
- No dependencies to install, starts automatically at login.

<p align="center"><img src="assets/screenshot-alerts.png" alt="The Hey Human icon in the menu bar with a list of alerts from several agents" width="820"></p>

## 1. Set up the host Mac (copy and paste)

Run this in Terminal on the Mac that should make the sounds:

```bash
curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash
```

That downloads Hey Human into `~/hey-human` and installs it. Running the same command
again later updates it. If you prefer to see each step, this does the same thing:

```bash
git clone https://github.com/zafrani/hey-human.git ~/hey-human && ~/hey-human/install.sh
```

You should then be able to hear it:

```bash
curl localhost:7777/notify
```

The installer starts the server, builds the menu bar app, keeps both running across
logins and restarts, and prints a block of agent instructions already filled in with
this Mac's address and access token.

The first time it starts, a **Setup Check** window opens and confirms that macOS
is letting Hey Human run, connect and play sound (see [Permissions](#permissions)).

Requirements: macOS 12 or later with Apple's command line tools, which provide
`/usr/bin/python3` and the Swift compiler (if they are missing, run
`xcode-select --install`). The first time another computer connects, macOS may ask
whether to allow incoming connections for Python — choose Allow.

## 2. Tell your agent (copy and paste)

Paste the block the installer printed into your agent's instructions — for example
`CLAUDE.md`, `AGENTS.md`, or a system prompt. To print it again later:

```bash
~/hey-human/agent-instructions.sh          # for agents on other computers
~/hey-human/agent-instructions.sh local    # for agents on the host Mac itself
```

It looks like this. If you copy it from here instead, replace `HOST` with the Mac's
name (shown in System Settings → General → Sharing → Local hostname) and `TOKEN`
with the `token` value in `~/hey-human/config.json`:

```markdown
## Alerting me with sound

You can make my Mac play a sound or speak to me. Do this whenever you finish a
task, hit a problem you cannot solve, or need my input before continuing.

    heyhuman() {  # usage: heyhuman <sound> "<who you are: task>" ["message to speak aloud"] ["details"]
      curl -fsS -m 5 -G "http://HOST.local:7777/notify" -H "Authorization: Bearer TOKEN" \
        --data-urlencode "sound=$1" --data-urlencode "from=${2:-}" \
        --data-urlencode "message=${3:-}" --data-urlencode "details=${4:-}" \
        --data-urlencode "host=$(hostname -s)" --data-urlencode "dir=$PWD" >/dev/null || true
    }

    heyhuman done    "Claude Code: login refactor"                                # finished, chime only
    heyhuman done    "Claude Code: login refactor" "The refactor is finished"     # finished, spoken
    heyhuman error   "Claude Code: login refactor" "The tests are failing" "3 of 41 fail in test_auth.py; the session cookie is never set"
    heyhuman input   "Claude Code: login refactor" "I need you to pick a port"    # blocked until I answer
    heyhuman warning "Claude Code: login refactor" "" "Done, but I skipped the flaky upload test"

The sounds are: done, error, input (I am blocked until you answer), warning.

Every alert is also kept in a list I read later if I was away, so make it
understandable on its own:
- 2nd argument: who you are and the task, in a few words. Always give it.
- 3rd argument: one short sentence that is spoken aloud. "" for a chime only.
- 4th argument: optional details, shown in the list but not spoken - what
  happened, what you need from me, where to look.

Rules:
- Send exactly one alert at the end of each task, not one per step.
- Never put secrets in an alert.
- If the alert fails (I may be offline), ignore it and carry on.
```

For an agent running on the host Mac itself, use `http://localhost:7777/notify` and
leave out the `-H "Authorization: ..."` part; local requests need no token.

## The menu bar list

The Hey Human speech bubble appears in the menu bar. When alerts arrive that you
have not looked at, a count appears beside it. Click it to scroll through recent alerts,
newest first:

- **Who called** — the name and task the agent gave.
- **What it said** — the spoken message, plus any written details.
- **Where it came from** — the computer (and its address, if it is not this Mac)
  and the folder the agent was working in.
- **When**, and an icon for the kind of alert.

The icon is **green** while sounds are on. The **pause** button (⏸) silences the
Mac — for a meeting, say — and turns the icon **red**. While
paused, alerts make no sound and nothing is spoken, but they are still collected in
the list, marked as having arrived silently. The button becomes a **play** button
(▶); press it to turn sound back on. The pause survives restarts. (The icon is also
red if the server is not running.)

Opening the list marks everything as seen; alerts that arrived since you last
looked carry a blue dot. Drag an alert sideways, or press its **×**, to remove
just that one; **Clear**
empties the list. Right-click the icon for a
shortcut menu: pause or resume sounds, clear all alerts, **Send Test…**, **Settings…**,
**Setup Check…** and **Quit Hey Human**. Quitting hides the icon until
your next login — sounds keep working without it. The last 200 alerts are kept in
`history.json`, which survives restarts.

<p align="center"><img src="assets/screenshot-menu.png" alt="The right-click menu on the Hey Human icon" width="820"></p>

## Settings

Click the icon, then the gear, to open the settings window:

<p align="center"><img src="assets/screenshot-settings.png" alt="The settings window" width="620"></p>

- **Sounds** — every named sound an agent can ask for. Rename one, change the audio
  it plays (any system sound, or **Choose File…** for your own audio file), set its
  volume and how many times it repeats, and press ▶ to hear it. **Add Sound**
  creates a new name agents can use straight away, as in `/play/deploy-failed`.
  You also choose which sound plays when an agent names none.
- **Voice** — which voice reads messages aloud, with a **Test** button.
- **Connection** — the port, whether other computers may connect, and the token
  they must send (copy it, or make a new one).
- **Copy Agent Instructions** — puts the ready-to-paste block for your agent on
  the clipboard.

Changes apply when you press **Save**. Sound and voice changes work immediately;
changing the port, token or outside access restarts the server if needed, and
agents then need fresh instructions. Everything is stored in `config.json`, which
you can also edit by hand.

## Testing it yourself

Click the icon, then **Test**. The test window lets you fill in everything an agent
can send — sound, who is calling, the spoken message, written details, host and
folder, plus volume, repeat, voice and speaking rate — and press **Send Test**. It
shows the server's reply, and the same request as a Terminal command you can copy.

<p align="center"><img src="assets/screenshot-test.png" alt="The test window" width="560"></p>

## Permissions

Hey Human does **not** need Accessibility, Screen Recording, Full Disk Access or any
other privacy permission, and never asks for them. A few ordinary macOS settings can
still stop it working, so **Setup Check** (the icon → gear → **Setup Check…**) looks
at each one and gives you a button that opens the right page of System Settings:

| Check | What can go wrong | Where to fix it |
|-------|-------------------|-----------------|
| Server is running | It crashed or was stopped | **Restart Server** button |
| Runs in the background | Its items were switched off under "Allow in the Background" (they may be listed as `python3` and `heyhuman-menubar`) | System Settings → General → Login Items |
| Other computers can connect | The macOS firewall is on and Python is not allowed incoming connections | System Settings → Network → Firewall → Options |
| Sound is on | The Mac is muted, or sounds are paused | System Settings → Sound, or the play button under the icon |

When the firewall is on, macOS asks once whether Python may accept incoming
connections — choose **Allow**. Agents on the host Mac itself are never affected by
the firewall.

## Sounds

| Name      | Meant for                         | Plays            |
|-----------|-----------------------------------|------------------|
| `done`    | Task finished                     | Glass            |
| `error`   | Something went wrong              | Sosumi, twice    |
| `input`   | Agent is waiting for your answer  | Ping             |
| `warning` | Finished, but needs a look        | Funk             |

Every macOS system sound also works by name: `basso`, `blow`, `bottle`, `frog`,
`funk`, `glass`, `hero`, `morse`, `ping`, `pop`, `purr`, `sosumi`, `submarine`, `tink`.

### Adding your own

- Drop an audio file (aiff, wav, mp3, m4a, …) into `~/hey-human/sounds/`.
  `sounds/fanfare.mp3` becomes the sound `fanfare`.
- Or add a named entry under `"sounds"` in `config.json`, optionally with defaults:

  ```json
  "deploy-failed": {"file": "sounds/klaxon.wav", "repeat": 3, "volume": 1.5}
  ```

Both take effect on the next request; no restart needed.
`curl localhost:7777/sounds` lists every available name.

## API

All endpoints accept GET or POST. Parameters can go in the query string, a JSON
body, or a form body.

| Endpoint       | What it does                                                  |
|----------------|---------------------------------------------------------------|
| `/notify`      | Plays `sound` (default `done`), then speaks `message` if given |
| `/play/<name>` | Plays one sound                                               |
| `/say`         | Speaks `message` (a plain-text POST body also works)          |
| `/sounds`      | Lists sound names                                             |
| `/history`     | Recent alerts, newest first                                   |
| `/history/clear` | Empties the list (only from the host Mac)                   |
| `/history/delete` | Removes one alert, `id=<alert id>` (only from the host Mac) |
| `/pause`, `/resume` | Silences or restores sound (only from the host Mac)      |
| `/health`      | Liveness check, no token needed                               |

| Parameter | Meaning                                                             |
|-----------|---------------------------------------------------------------------|
| `sound`   | Sound name. An empty value plays no sound.                          |
| `message` | Text to speak after the sound (max 1000 characters).                |
| `from`    | Who is calling and for what task. Shown as the alert's title.       |
| `details` | Extra text shown in the list but not spoken (max 2000 characters).  |
| `host`, `dir` | The caller's computer name and working folder, shown in the list. |
| `volume`  | 0–2, where 1 is normal.                                             |
| `repeat`  | Play the sound 1–10 times.                                          |
| `voice`   | Voice name; `say -v '?'` lists the ones installed.                  |
| `rate`    | Speaking rate in words per minute.                                  |
| `token`   | Access token, as an alternative to the `Authorization` header.      |

```bash
curl localhost:7777/play/error
curl "localhost:7777/notify?sound=input&message=I+need+your+answer"
curl localhost:7777/say -d "The build finished"
curl localhost:7777/notify -H 'Content-Type: application/json' \
  -d '{"sound": "error", "message": "Tests failed", "volume": 1.5}'
```

Alerts queue up and play one at a time, so they never talk over each other.

## Configuration and security

`config.json` is created next to the script on first run and is never committed.

| Key             | Default     | Notes                                                        |
|-----------------|-------------|--------------------------------------------------------------|
| `port`          | `7777`      | Re-run `./install.sh` after changing.                        |
| `host`          | `0.0.0.0`   | Set to `127.0.0.1` to refuse other computers entirely.       |
| `token`         | random      | Required from other computers. `""` disables the check.      |
| `default_sound` | `done`      | Used by `/notify` when no sound is given.                    |
| `voice`         | system      | Default voice for spoken messages.                           |
| `sounds`        | see above   | Named sounds.                                                |

Requests from the Mac itself never need the token; requests from anywhere else do.
Traffic is plain HTTP, so use it on a network you trust (home, office, VPN or
Tailscale) and do not forward the port to the internet.

## Managing it

```bash
tail -f ~/Library/Logs/heyhuman.log        # see requests as they arrive
curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash   # update
~/hey-human/uninstall.sh                    # stop and remove the login service
```

Re-run `./install.sh` if you move the folder.
