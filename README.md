# macalarm

Let your AI agents get your attention with sound. macalarm is a tiny server for
your Mac: an agent sends one HTTP request, and your Mac plays a chime or speaks a
message aloud — "done", "something broke", "I need your answer".

- Works for agents on the same Mac and on other computers on your network.
- Different sounds for different situations, and you can add your own.
- Can read a message aloud using the Mac's built-in voice.
- One Python file, no dependencies, starts automatically at login.

## 1. Set up the host Mac (copy and paste)

Run this in Terminal on the Mac that should make the sounds:

```bash
git clone https://github.com/zafrani/macalarm.git ~/macalarm && ~/macalarm/install.sh
```

You should then be able to hear it:

```bash
curl localhost:7777/notify
```

The installer starts the server, keeps it running across logins and restarts, and
prints a block of agent instructions already filled in with this Mac's address and
access token.

Requirements: macOS with `/usr/bin/python3` (if it is missing, run
`xcode-select --install`). The first time another computer connects, macOS may ask
whether to allow incoming connections for Python — choose Allow.

## 2. Tell your agent (copy and paste)

Paste the block the installer printed into your agent's instructions — for example
`CLAUDE.md`, `AGENTS.md`, or a system prompt. To print it again later:

```bash
~/macalarm/agent-instructions.sh          # for agents on other computers
~/macalarm/agent-instructions.sh local    # for agents on the host Mac itself
```

It looks like this. If you copy it from here instead, replace `HOST` with the Mac's
name (shown in System Settings → General → Sharing → Local hostname) and `TOKEN`
with the `token` value in `~/macalarm/config.json`:

```markdown
## Alerting me with sound

You can make my Mac play a sound or speak to me. Do this whenever you finish a
task, hit a problem you cannot solve, or need my input before continuing.

    alert() {  # usage: alert <sound> ["message to speak aloud"]
      curl -fsS -m 5 -G "http://HOST.local:7777/notify" -H "Authorization: Bearer TOKEN" \
        --data-urlencode "sound=$1" --data-urlencode "message=${2:-}" >/dev/null || true
    }

    alert done                                # task finished
    alert done "The refactor is finished"     # finished, with a spoken summary
    alert error "The tests are failing"       # something went wrong
    alert input "I need you to pick a port"   # blocked until I answer
    alert warning                             # finished, but something needs a look

Rules:
- Send exactly one alert at the end of each task, not one per step.
- Keep spoken messages to one short sentence. Never put secrets in them.
- If the alert fails (I may be offline), ignore it and carry on.
```

For an agent running on the host Mac itself, use `http://localhost:7777/notify` and
leave out the `-H "Authorization: ..."` part; local requests need no token.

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

- Drop an audio file (aiff, wav, mp3, m4a, …) into `~/macalarm/sounds/`.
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
| `/health`      | Liveness check, no token needed                               |

| Parameter | Meaning                                                             |
|-----------|---------------------------------------------------------------------|
| `sound`   | Sound name. An empty value plays no sound.                          |
| `message` | Text to speak after the sound (max 1000 characters).                |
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
tail -f ~/Library/Logs/macalarm.log        # see requests as they arrive
cd ~/macalarm && git pull && ./install.sh  # update
~/macalarm/uninstall.sh                    # stop and remove the login service
```

Re-run `./install.sh` if you move the folder.
