<p align="center"><img src="brand/logo.svg" width="96" alt="Culprit logo"></p>

<h1 align="center">Culprit</h1>

<p align="center">Slow internet? Meet the culprit.<br>A native macOS menu bar app that names what's slowing your connection, then proves it.</p>

<p align="center"><a href="https://github.com/elattariyassine/culprit/releases/latest/download/Culprit.zip"><b>Download for macOS</b></a> · <a href="https://culprit.elattariyassine.me">Website</a></p>

![Three Culprit panels with sample data: Mail is filling the upload, the connection recovers once Mail is paused, and a network that needs a sign-in](brand/panel.png)

## What it tells you

| Verdict | How it knows | What you do |
|---|---|---|
| An app is filling your connection | Replies slow down while one app makes up at least half the traffic | Pause it from the panel |
| This network wants you to sign in | Apple's test page is replaced and no site answers | Open the sign-in page |
| Your Wi-Fi is weak here | Data gets lost before the router, and the signal is low | Move closer |
| It's between this Mac and your router | Same losses, good signal | Restart the router, or try a cable |
| It's beyond your router | The router answers fast, the internet doesn't, and no app explains it | Send your provider the copied report |
| Site names are slow to look up | The connection is fine but lookups take over half a second | Try another DNS server |
| It's only one site | Google, GitHub and Apple are tried, and one fails | Wait. It isn't you |

## Proof, not a guess

**Pause** freezes the suspected app, waits for its leftover data to clear, and measures again. If the connection recovers, the app stays paused until you resume it. If it doesn't, the app is cleared and runs on.

A paused app is never left behind. It resumes when you quit Culprit, when the Mac sleeps, at logout and shutdown, and within seconds if Culprit crashes or is force quit. System services can't be paused.

## Install

1. Download [Culprit.zip](https://github.com/elattariyassine/culprit/releases/latest/download/Culprit.zip), unzip it and move Culprit to Applications.
2. Open it. The build isn't notarized, so macOS blocks the first launch:
   - **macOS 15 or later:** open System Settings → Privacy & Security and click **Open Anyway**.
   - **macOS 14:** right-click Culprit, choose **Open**, then confirm.
3. The panel opens by itself the first time. After that, click the four bars in the menu bar. If a notch hides them, open Culprit again from Applications or Spotlight.

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

## Privacy

No account, no analytics, no server. A check runs only when you open the panel, press **Check again** or pause an app. It contacts your router, `1.1.1.1`, `8.8.8.8`, Google, GitHub, Apple and your DNS server. Culprit sees how much each app sends and receives, never what or to whom.

## Limits

- It measures delay and loss, not top speed. It isn't a speed test.
- It can't see other devices. A TV filling the connection shows up as "beyond your router".
- On a VPN it can't tell the VPN from your provider, so it suggests turning the VPN off to compare.
- App jams were tested on a real network. The Wi-Fi, provider, VPN and sign-in verdicts are tested with simulated measurements only, so [reports](https://github.com/elattariyassine/culprit/issues) are welcome. Attach the text from **Copy report**.

## How it works

For about six seconds Culprit pings the router and two public addresses, times three sites and one DNS lookup, and reads per-app traffic from macOS's `nettop`. A pure function, [`diagnose`](Sources/CulpritCore/Diagnosis.swift), turns those numbers into one verdict. It needs no admin password and no special permissions. Pausing is a plain `SIGSTOP`, and resuming is `SIGCONT`.

## Build from source

Needs Xcode 16 or later (Swift 6).

```bash
swift test          # includes pausing and resuming real processes
./bundle.sh         # builds build/Culprit.app, build/Culprit.zip and build/probe
open build/Culprit.app
```

`build/probe` prints the same diagnosis in the terminal. `CULPRIT_LIVE=1 swift test --filter live` jams your real upload with up to 20 MB and checks that the culprit is named and proven. `build/Culprit.app/Contents/MacOS/Culprit --snapshot <folder>` renders every state of the panel to PNG files.

| Folder | What's in it |
|---|---|
| `Sources/CulpritCore` | Measuring and diagnosing |
| `Sources/Culprit` | The menu bar app |
| `Sources/probe` | The terminal version |
| `Tests` | Verdict rules, pause safety and the live test |
| `brand` | Logo and app icon |
| `site` | The landing page: static files, no build step. `scene.js` is the 3D scene, `three.js` a trimmed copy of the library |

## Releasing

Push a version tag. The release workflow runs the tests, builds the app with that version and publishes `Culprit.zip` as a GitHub Release. The website always links to the latest release.

```bash
git tag v0.1.0 && git push origin v0.1.0
```

## License

[MIT](LICENSE)
