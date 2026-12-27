<p align="center"><img src="assets/logo.jpg" alt="Hey Human logo" width="140"></p>

<h1 align="center">Hey Human</h1>

<p align="center">
  <b>Your AI agents can finally tap you on the shoulder.</b><br>
  One request from an agent, and your Mac chimes or speaks: <i>"done"</i>, <i>"something broke"</i>, <i>"I need your answer"</i>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-12%2B-blue" alt="macOS 12 or later">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen" alt="No dependencies">
  <img src="https://img.shields.io/badge/install-one%20command-orange" alt="One-command install">
</p>

<p align="center"><img src="assets/screenshot-alerts.png" alt="The Hey Human icon in the menu bar with a list of alerts from several agents" width="820"></p>

## ⚡ TL;DR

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

## ✨ What you get

| | |
|---|---|
| 🔔 **Sounds that mean something** | Different chimes for done, error, needs input and warning. Add your own. |
| 🗣️ **Spoken messages** | Your Mac reads the agent's message aloud in any installed voice. |
| 📋 **A list of what you missed** | Who called, from which computer and folder, what they said, and when. |
| ⏸️ **Pause for meetings** | Silence everything with one click. Alerts are still collected. |
| 🌐 **Any agent, any computer** | Works from this Mac or others on your network, with a token. |
| 📱 **On your phone too** | Optional Android app gets every alert as a push notification, wherever you are. |
| 🪶 **Nothing to maintain** | No dependencies. Starts at login. One command to update. |

## 🚀 Install

```bash
curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash
```

Then check you can hear it:

```bash
curl localhost:7777/notify
```

- Installs into `~/hey-human`, starts now, and starts again at every login.
- Prints the agent instructions, already filled in with this Mac's address and token.
- Opens a **Setup Check** window the first time, to confirm macOS is letting it run.
- Run the same command again any time to update.

**Needs:** macOS 12 or later and Apple's command line tools. If they are missing, run `xcode-select --install` first.

<details>
<summary>Prefer to see each step?</summary>

```bash
git clone https://github.com/zafrani/hey-human.git ~/hey-human && ~/hey-human/install.sh
```

</details>

## 🤖 Tell your agent

Paste the block the installer printed into your agent's instructions: `CLAUDE.md`, `AGENTS.md`, or a system prompt.

Lost it? Print it again, or use **Copy Agent Instructions** in Settings:

```bash
~/hey-human/agent-instructions.sh          # for agents on other computers
~/hey-human/agent-instructions.sh local    # for agents on the host Mac itself
```

<details>
<summary>See what the block looks like</summary>

If you copy it from here, replace `HOST` with the Mac's name (System Settings → General → Sharing → Local hostname) and `TOKEN` with the `token` value in `~/hey-human/config.json`.

The printed version lists every address your Mac can be reached at (its Tailscale address if you use Tailscale, its `.local` name, and its current network address), and the agent uses the first one that answers. Add more after `HOST.local`, separated by spaces.

```markdown
## Alerting me with sound

You can make my Mac play a sound or speak to me. Do this whenever you finish a
task, hit a problem you cannot solve, or need my input before continuing.

    heyhuman() {  # usage: heyhuman <sound> "<who you are: task>" ["message to speak aloud"] ["details"]
      local h
      for h in HOST.local; do  # my Mac's addresses; the first one that answers wins
        curl -fsS --connect-timeout 2 -m 5 -G "http://$h:7777/notify" -H "Authorization: Bearer TOKEN" \
          --data-urlencode "sound=$1" --data-urlencode "from=${2:-}" \
          --data-urlencode "message=${3:-}" --data-urlencode "details=${4:-}" \
          --data-urlencode "host=$(hostname -s)" --data-urlencode "dir=$PWD" >/dev/null 2>&1 && return 0
      done
      return 0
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

For an agent on the host Mac itself, use `localhost` as the only address and leave out the `-H "Authorization: ..."` part. Local requests need no token.

</details>

## 🔔 The menu bar

Click the speech bubble to see recent alerts, newest first.

| You see | It means |
|---|---|
| 🟢 Green icon | Sounds are on |
| 🔴 Red icon | Sounds are paused, or the server is not running |
| A number beside the icon | Alerts you have not looked at yet |
| 🔵 Blue dot on an alert | It arrived since you last looked |

| To do this | Do this |
|---|---|
| Silence sounds | Press ⏸. Press ▶ to turn them back on. |
| Remove one alert | Drag it sideways, or press its **×** |
| Remove all alerts | Press **Clear** |
| Send a test alert | Press **Test** |
| Change settings | Press the gear |
| Quit, and everything else | Right-click the icon |

<p align="center"><img src="assets/screenshot-menu.png" alt="The right-click menu on the Hey Human icon" width="820"></p>

While paused, alerts make no sound but still land in the list, marked as silent. The pause survives restarts. The last 200 alerts are kept.

## 🎚️ Settings

Click the icon, then the gear.

<p align="center"><img src="assets/screenshot-settings.png" alt="The settings window" width="620"></p>

| Section | What you can change |
|---|---|
| **Sounds** | Each named sound: its audio (system sound or your own file), volume and repeats. ▶ previews it. **Add Sound** creates a new name agents can call. |
| **Voice** | Which voice reads messages aloud. |
| **Connection** | The port, whether other computers may connect, and the token they must send. |
| **Phone Alerts** | Turns on push to the phone app and shows its pairing code. |
| **Copy Agent Instructions** | Puts the ready-to-paste block on your clipboard. |

Press **Save** to apply. If you change the port, token or outside access, give your agents fresh instructions.

## 🧪 Test it yourself

Click the icon, then **Test**. Fill in anything an agent can send, press **Send Test**, and see the server's reply plus the same request as a Terminal command.

<p align="center"><img src="assets/screenshot-test.png" alt="The test window" width="560"></p>

## 📱 Phone app

Get every alert as a push notification on your phone, even when the app is closed
and you are away from your Mac. The app also keeps a list of alerts you can swipe away.

**Android works today. iPhone is not set up yet** (it needs a paid Apple Developer account).

It uses Google's free Firebase service to deliver notifications, through a project
that belongs to you. One-time setup, about ten minutes:

| Step | What to do |
|---|---|
| **1. Create a Firebase project** | At [console.firebase.google.com](https://console.firebase.google.com), choose **Add project**. Any name; Analytics can be off. |
| **2. Add the Android app** | In the project, choose **Add app → Android**. Package name: `com.heyhuman.hey_human`. Download `google-services.json` and put it in `mobile/android/app/`. |
| **3. Give your Mac the key** | In Firebase, open **Project settings → Service accounts → Generate new private key**. Then on your Mac: Hey Human icon → gear → **Phone Alerts → Choose Key File…** and pick the downloaded file. |
| **4. Install the app** | Connect your phone by USB with USB debugging on, then run the command below. |
| **5. Pair** | Open the app, tap **Enter Pairing Code**, and type the code shown under **Phone Alerts** on your Mac. Allow notifications when asked. |
| **6. Test** | Press **Send Test Push** on your Mac. |

```bash
cd ~/hey-human/mobile && flutter build apk --release && flutter install --release
```

You need [Flutter](https://docs.flutter.dev/get-started/install) to build it. No cable? Copy
`mobile/build/app/outputs/flutter-apk/app-release.apk` to the phone and open it.

<details>
<summary>How it works, and what leaves your Mac</summary>

- Every alert your Mac receives is also sent to a private Firebase topic. The phone
  subscribes to that topic, so it never needs a network route to your Mac.
- The pairing code is the topic's name. Anyone with the code **and** a copy of your
  app build could read your alerts, so treat it like a password.
- Alert text (who called, the message and details) passes through Google's servers
  on its way to the phone. If that is not acceptable, leave Phone Alerts off.
- The service account key stays on your Mac in `firebase-service-account.json`. It is
  never committed. **Remove Key** in Settings turns phone alerts off.
- Alerts that arrive while sounds are paused on the Mac are still sent to the phone.

</details>

## 🎵 Sounds

| Name | Use it when | Plays |
|---|---|---|
| `done` | The task is finished | Glass |
| `error` | Something went wrong | Sosumi, twice |
| `input` | The agent is waiting for your answer | Ping |
| `warning` | Finished, but needs a look | Funk |

**Add your own** in Settings, or drop an audio file into `~/hey-human/sounds/`: `fanfare.mp3` becomes the sound `fanfare`. No restart needed.

<details>
<summary>More sound options</summary>

Every macOS system sound also works by name: `basso`, `blow`, `bottle`, `frog`, `funk`, `glass`, `hero`, `morse`, `ping`, `pop`, `purr`, `sosumi`, `submarine`, `tink`.

You can also add a named entry under `"sounds"` in `config.json`, optionally with defaults:

```json
"deploy-failed": {"file": "sounds/klaxon.wav", "repeat": 3, "volume": 1.5}
```

`curl localhost:7777/sounds` lists every available name.

</details>

## 🛰️ Agents on another computer can't reach it?

| Symptom | Cause | Fix |
|---|---|---|
| The name `Something.local` will not resolve | `.local` names do not cross routers, and some agent shells cannot look them up at all | Use the printed instructions: they also try the Mac's network address |
| Works at home, fails elsewhere | The two computers are on different networks | Put both on [Tailscale](https://tailscale.com); its address works from anywhere and is tried first |
| Stopped working after the Mac moved or restarted | The Mac's network address changed | Copy fresh agent instructions from Settings |
| Connection refused | Outside access is off, or the firewall is blocking Python | Run **Setup Check** |

## 🔐 Permissions

**None of the scary ones.** Hey Human does not need Accessibility, Screen Recording or Full Disk Access, and never asks for them.

Four ordinary macOS settings can still get in the way. **Setup Check** (icon → gear → **Setup Check…**) tests each one and opens the right page of System Settings for you.

| Check | What can go wrong | Where to fix it |
|---|---|---|
| Server is running | It crashed or was stopped | **Restart Server** button |
| Runs in the background | Its items were switched off (they may be listed as `python3` and `heyhuman-menubar`) | System Settings → General → Login Items |
| Other computers can connect | The firewall is on and Python is not allowed in | System Settings → Network → Firewall → Options |
| Sound is on | The Mac is muted, or sounds are paused | System Settings → Sound, or ▶ under the icon |

If macOS asks whether Python may accept incoming connections, choose **Allow**. Agents on the host Mac itself are never affected by the firewall.

## 📖 Reference

<details>
<summary><b>API</b>: endpoints and parameters</summary>

All endpoints accept GET or POST. Parameters can go in the query string, a JSON body, or a form body.

| Endpoint | What it does |
|---|---|
| `/notify` | Plays `sound` (default `done`), then speaks `message` if given |
| `/play/<name>` | Plays one sound |
| `/say` | Speaks `message` (a plain-text POST body also works) |
| `/sounds` | Lists sound names |
| `/history` | Recent alerts, newest first |
| `/history/clear` | Empties the list (only from the host Mac) |
| `/history/delete` | Removes one alert, `id=<alert id>` (only from the host Mac) |
| `/pause`, `/resume` | Silences or restores sound (only from the host Mac) |
| `/push`, `/push/test` | Phone push status, and a test push (only from the host Mac) |
| `/health` | Liveness check, no token needed |

| Parameter | Meaning |
|---|---|
| `sound` | Sound name. An empty value plays no sound. |
| `message` | Text to speak after the sound (max 1000 characters). |
| `from` | Who is calling and for what task. Shown as the alert's title. |
| `details` | Extra text shown in the list but not spoken (max 2000 characters). |
| `host`, `dir` | The caller's computer name and working folder, shown in the list. |
| `volume` | 0–2, where 1 is normal. |
| `repeat` | Play the sound 1–10 times. |
| `voice` | Voice name; `say -v '?'` lists the ones installed. |
| `rate` | Speaking rate in words per minute. |
| `token` | Access token, as an alternative to the `Authorization` header. |

```bash
curl localhost:7777/play/error
curl "localhost:7777/notify?sound=input&message=I+need+your+answer"
curl localhost:7777/say -d "The build finished"
curl localhost:7777/notify -H 'Content-Type: application/json' \
  -d '{"sound": "error", "message": "Tests failed", "volume": 1.5}'
```

Alerts queue up and play one at a time, so they never talk over each other.

</details>

<details>
<summary><b>Configuration and security</b>: config.json and the token</summary>

`config.json` is created next to the script on first run and is never committed. The Settings window edits the same file.

| Key | Default | Notes |
|---|---|---|
| `port` | `7777` | Re-run `./install.sh` after changing it by hand. |
| `host` | `0.0.0.0` | Set to `127.0.0.1` to refuse other computers entirely. |
| `token` | random | Required from other computers. `""` disables the check. |
| `default_sound` | `done` | Used by `/notify` when no sound is given. |
| `voice` | system | Default voice for spoken messages. |
| `sounds` | see Sounds | Named sounds. |

Requests from the Mac itself never need the token; requests from anywhere else do. Traffic is plain HTTP, so use it on a network you trust (home, office, VPN or Tailscale) and do not forward the port to the internet.

</details>

<details>
<summary><b>Managing it</b>: logs, updating, uninstalling</summary>

```bash
tail -f ~/Library/Logs/heyhuman.log        # see requests as they arrive
curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash   # update
~/hey-human/uninstall.sh                    # stop and remove the login services
```

Re-run `./install.sh` if you move the folder. Quitting from the right-click menu hides the icon until your next login; sounds keep working without it.

</details>
