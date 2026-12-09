# OpenWatch

OpenWatch is a small, native watchOS client for [OpenCode](https://opencode.ai): see what your
agents are doing, approve tools, answer questions and reply from your wrist.

An iPhone companion app pairs once (QR scan or pasted link) and hands the server
address and token to the Watch. After that the Watch talks to the OpenCode server
directly over LAN or cellular — and asks the iPhone for a snapshot when it is
reachable, which keeps the Watch radio asleep. Direct access is always the
fallback, so the Watch still works on its own away from the phone.

Screenshots use the app’s built-in demo fixtures (`-OC_DEMO fixtures`), not a real
server or session data.

| Watch home | Permission | Question | New session | iPhone |
| --- | --- | --- | --- | --- |
| ![home](docs/home.png) | ![permission](docs/permission.png) | ![question](docs/question.png) | ![new session](docs/new-session.png) | ![phone](docs/phone.png) |

## What it does

- **Needs you** — pending permissions and questions surfaced first, with a tap to
  allow once, always allow, or reject, one-tap single answers, and checkbox
  multi-select answers. **Always** first confirms what it will stop asking about
  — the server's `save` patterns, deduped and capped at eight with a “+N more”
  row — so a permanent rule is never written blind.
- **Visible failures** — a failed approval, answer, reply or stop shows the
  server’s message on the Watch, inline on the request and in the reply sheet,
  and records it in a log you can review on the iPhone.
- **Watch log** — the iPhone’s WATCH LOG card always shows the latest recorded
  failure (or “no errors yet”) and opens the full, shareable list.
- **Working** — sessions with a run in flight, plus the latest line the agent wrote.
- **Recent** — the last few sessions, with a cleaned preview of the newest message.
- **Reply** — dictation or scribble, with quick replies ("Continue", "Looks good",
  "Try again"), delivered to the session's prompt endpoint.
- **Sketch** — draw with a finger in the reply sheet and send it as a PNG; the
  Watch has no camera or photo picker, so a sketch is the one image it can make
  on its own.
- **New session** — pick a recent project, dictate what to do, and the agent starts
  immediately.
- **Stop** — interrupt a running session.
- **Complications** — a circular/rectangular/inline complication and Smart Stack
  widget show the needs-you count and the top request, and deep-link into that
  session.
- **Transport-aware** — the Watch asks the iPhone for a snapshot when it is
  reachable (low-power WatchConnectivity), and goes straight to the server over
  cellular when it isn’t. The active cadence is 15, 25 or 30 seconds; idle backs
  off to 60 and Low Power Mode to 120.
- **Refresh setting** — change the active cadence on the iPhone’s REFRESH card or
  in the Watch’s server sheet; the phone’s choice is sent to the Watch.

## Battery, transport, and refresh

The transport, cadence, preview and complication choices are documented in
[docs/transport.md](docs/transport.md), including the APNs relay options. The
short version: the Watch only fetches previews for working or waiting sessions
(idle previews load when you open them), the complication reads a cached glance
instead of using the network, and the server sheet shows the request count and
duration of the last refresh so the savings are measurable.

## How pairing works

```
Mac: opencode serve  ──  opencode pair  ──▶  QR / link
                                                 │
iPhone app: scan or paste ── GET /auth/connect/<code> ──▶ token
                                                 │
                                    WatchConnectivity applicationContext
                                                 ▼
Watch app: stores URL + token in the Keychain, then talks to the server directly
            (or asks the iPhone for a snapshot when it is reachable)
```

The Watch has its own config screen too (**Set up manually**), which is useful for
an `http://` LAN address and a token copied from `opencode pair`.

If the iPhone ever loses its copy — reinstall, new phone, or an accidental
Unpair — **Restore from Watch** asks the Watch for the config it is still
running on, over a transient WatchConnectivity message. It is only offered while
the iPhone has no config, so it can never overwrite a live one, and Unpair still
means what it says on the iPhone side.

## Requirements

- OpenCode v2 on the Mac (`opencode pair` requires a recent v2 build)
- Xcode 27.2 or newer (the project uses XcodeGen; iOS 18+, watchOS 11+)
- An Apple Watch paired to the iPhone for the automatic hand-off; the Watch app
  also works standalone if you enter the server manually

## Getting started

1. On the Mac, in the project you want to control:
   ```sh
   opencode pair
   ```
   At home this prints LAN addresses. Away from home, expose the server through
   OpenCode's tunnel:
   ```sh
   opencode pair --remote
   ```
   The Watch needs a route to the server. A tailnet address (100.x) is not
   routable from watchOS, so use the LAN address or the remote https URL.
2. Build and install the iPhone app (below), scan the QR or paste the link.
3. Open **OpenCode** on the Watch. If it is still on the pairing screen, tap
   **Sync from iPhone**, or use **Set up manually**.

## Build

```sh
brew install xcodegen        # once
xcodegen generate
open OCWatch.xcodeproj
```

Pick the **OCWatchPhone** scheme for the iPhone app; the Watch app is embedded and
installs with it. For a device build set your team in `project.yml`
(`DEVELOPMENT_TEAM`) and regenerate.

Command line:

```sh
# iPhone, embedded Watch app included
xcodebuild -project OCWatch.xcodeproj -scheme OCWatchPhone \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
```

There is a small helper for the Watch simulator:

```sh
scripts/run-watch.sh            # build, install and launch on the 46mm Series 12
OC_DEV_URL=http://127.0.0.1:4097 OC_DEV_TOKEN=... scripts/run-watch.sh
```

`OC_DEV_URL`/`OC_DEV_TOKEN` (Debug only) seed a server so you can iterate without
pairing. `-OC_DEMO 1` (a launch argument, or the `OC_DEMO=1` env var) injects a
pending permission and question for screenshots; `-OC_DEMO_SCREEN session|form`
opens one directly.

## Layout

| Path | What |
| --- | --- |
| `Shared/OpenCodeAPI.swift` | Minimal V2 REST client: info, sessions, messages, pending requests, replies, prompts, interrupt |
| `Shared/Models.swift` | Wire models and the derived session snapshot |
| `Shared/SnapshotService.swift` | Shared snapshot builder used by both the Watch and the iPhone relay |
| `Shared/Cadence.swift` | Active refresh cadence (15/25/30s) |
| `Shared/WatchEventLog.swift` | Small, non-secret failure log synced to the phone |
| `Shared/ServerStore.swift` | Keychain token + defaults record |
| `App/` | iPhone companion: QR scanner, paste/manual pairing, WatchConnectivity hand-off |
| `Watch/` | watchOS app: root, home, session detail, new session, setup, request cards, phone relay |
| `WatchWidgets/` | WidgetKit complication + Smart Stack extension (cache-only) |
| `App/WatchLogView.swift` | iPhone review/share/clear for Watch failures |
| `project.yml` | XcodeGen project (three targets; Watch app and widget are embedded in the iPhone app) |
| `Shared/Fonts/` | OpenMono, the typeface both apps are set in (SIL OFL, `OFL.txt` alongside) |
| `Shared/OpenMonoFont.swift` | Registers the bundled faces at launch, before the first view is built |

### Type

Both apps are set in **OpenMono**, Anomaly's Iosevka build — the face OpenCode
itself uses: a wider cell, a dotted zero, a serifed i and l. It ships as five
static TTFs under the SIL Open Font License; the generated Info.plist can't
carry a font array, so `OpenMonoFont.register()` runs in each app's `init`.

The OpenWatch wordmark is a sibling of the OpenCode one, cut on the same grid:
4x7 modules of 120 units, one module of stroke, no curves and no diagonals.
`w` takes five modules, because two valleys don't fit in four without a diagonal.

### Endpoints used

- `GET /api/info` — server identity and version
- `GET /api/session?parentID=null&archived=false&order=desc` — root sessions
- `GET /api/session/active` — runs in flight (with a `time.busy > time.idle` fallback)
- `GET /api/session/{id}/message?order=desc&limit=6` — preview text
- `GET /api/permission/request?location[directory]=…`
- `GET /api/form?location[directory]=…`
- `POST /api/session/{id}/permission/{requestID}/reply` — `{"decision":"once|always|reject"}`
- `POST /api/session/{id}/form/{formID}/reply` — `{"answer":{…}}`
- `POST /api/session/{id}/prompt` — `{"id":"msg_…","text":"…"}`, plus
  `"files":[{"uri":"data:image/png;base64,…","name":"sketch.png"}]` for a sketch
- `POST /api/session/{id}/interrupt?resume=true`
- `GET /auth/connect/{code}` — single-use pairing redemption

- `POST /api/session` — `{"id","location":{"directory"}}` for a new session
- `GET /api/location` — the server's default directory

Pending requests are directory-scoped: the Watch only asks for directories of the
sessions it is showing (at most four), because a location read boots that
directory's service graph on the server.

## Complications and the Smart Stack

The `OCWatchWidgets` extension ships accessory circular, rectangular, inline and
corner families. Long-press the watch face → **Edit** → **Complications**, or find
**OpenCode** in the Smart Stack. It is fed by a small glance record in the app
group (`group.com.jakedowns.ocwatch`), written by the Watch app after every poll.
The widget itself does no networking; the app calls `WidgetCenter` to reload the
timeline. Tapping it opens the session that needs you (or Home).

The glance contains counts and titles only — no pairing token, prompt text or
message body.

## Install on the paired iPhone and Watch

Set `DEVELOPMENT_TEAM` in `project.yml` to your Apple Developer team. On a device,
automatic signing creates the profiles and the app group; the Watch must be
registered and in Developer Mode.

```sh
xcodebuild -project OCWatch.xcodeproj -scheme OCWatchPhone \
  -destination 'platform=iOS,id=<iphone-udid>' -allowProvisioningUpdates build

xcrun devicectl device install app --device <iphone-udid> \
  build/Build/Products/Debug-iphoneos/OpenWatch.app

# The Watch app can be pushed directly when the bridge is slow:
xcrun devicectl device install app --device <watch-udid> \
  build/Build/Products/Debug-iphoneos/OpenWatch.app/Watch/OCWatch.app
```

Developer Mode must be on for the Watch (Settings → Privacy & Security). The Watch
app is also embedded in the iPhone app, so a normal install from Xcode puts it on
the Watch once the two are paired.

## When the Watch crashes

The Watch app writes a breadcrumb for each risky step — launch (with build and
the step the previous run stopped on), `relay ask`/`relay reply`/`relay miss`,
`refresh direct`, `refresh failed`, `reply send`/`reply ok` — and the iPhone's
WATCH LOG card shows them. A crash leaves the last step it reached.

Device crash reports carry no symbols, so archive each build once:

```bash
scripts/watch-crash.py --archive     # keep this build's dylibs, keyed by UUID
scripts/watch-crash.py --pull        # copy systemCrashLogs off the Watch
scripts/watch-crash.py               # symbolise and classify the newest report
scripts/watch-crash.py --all         # one line per crash
```

The verdict names known traps, e.g. a WatchConnectivity reply handler that ran
as a `@MainActor` closure (fixed in `e8605c6`, so a build reporting `0.1 (1)`
still has it).

## Known limits (v1)

- **No push yet.** The Watch refreshes while the app is open and the complication
  reflects the last glance; a request raised while both are closed shows up the
  next time either wakes. [docs/transport.md](docs/transport.md) lays out the APNs
  relay options.
- **Phone relay is opportunistic.** It only runs while the iPhone app is reachable;
  otherwise the Watch falls back to direct cellular.
- **One server**, no multi-server switcher.
- **Text input** is dictation/scribble through watchOS's own entry sheet.
- **Images** go one way, and only as a sketch: watchOS has no photo library picker
  (`PHPickerViewController` and `UIImagePickerController` are
  `API_UNAVAILABLE(watchos)`), no PencilKit, and no camera access from an app.
- Rich tool output, diffs and attachments are not rendered; the Watch shows the
  agent's prose and one-line tool status.
- WatchConnectivity needs the phone app and the embedded Watch app to be installed
  as a pair; installing only the `.watchkitapp` bundle by hand makes the iPhone
  report "not installed" until the phone app installs it.

## Security

- The pairing token lives in the iOS/watchOS Keychain (`kSecAttrAccessibleAfterFirstUnlock`).
- The Watch uses HTTP Basic (`opencode:<token>`) directly against the server, same as
  the mobile apps.
- On a LAN that means plain `http://`; outside the LAN use the `https://` tunnel URL.
- WatchConnectivity's `applicationContext` is encrypted in transit by the OS.
