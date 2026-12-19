<p align="center"><img src="docs/icon.png" width="128" height="128" alt="Halo's icon: a glowing ring on a dark background"></p>

# Halo

Halo is an open-source menu bar app that controls the glowing Apple logo on the lid of a MacBook Pro with the PROLED XDR display. It sets the brightness on its own, independent of the screen. It can also make the logo breathe, follow your battery, pulse to music, show what your coding agent is doing, and flash for calls, meetings and notifications.

> Halo uses private macOS interfaces (CoreBrightness). It needs no root access and changes nothing permanent: quitting restores Apple's behaviour. A macOS update could still break it. Halo is not made by or affiliated with Apple.

## Install

1. Download `Halo-<version>.zip` from [Releases](https://github.com/oluwatobiiloba/halo/releases).
2. Unzip it and move `Halo.app` to your Applications folder.
3. Open it. Halo lives in the menu bar; click its icon to start.

Releases are signed with a Developer ID and notarized by Apple, so they open without warnings. You can also [build Halo yourself](#build-and-run).

## Features

**Modes** (pick one in the menu):

| Mode | What the logo does |
| --- | --- |
| Steady | Stays on at your brightness. |
| Breathe | Fades in and out about once every 5 seconds. |
| Battery | Dims as the battery runs down. |
| Mic | Reacts to sound in the room. |
| Music | Follows the beat of whatever your Mac plays, builds with the music, and flashes on the drop. An intensity slider and a Classic mode are included. |
| Agents | Breathes while Claude Code or Codex works, glows softly while it waits, and double-blinks when it needs you. |
| Load | Glows brighter as your Mac works harder (CPU and heat). |

**Everywhere:**

- **Brightness** independent of the screen. Turn on *Match screen brightness* to follow the screen instead.
- **Off**, which stays off after you quit, until you turn it on again.
- **Quick toggle** from the menu bar or with ⌃⌘B.
- **Lid closed:**
  - *Keep glowing when closed:* the logo stays on with the lid shut.
  - *Sleep light:* a slow breathe while the lid is closed.
  - Without an external display, Halo keeps the Mac awake for up to 30 minutes.

**Alerts** (each one is optional):

- **Incoming calls:** a fast flicker while a call banner is showing (FaceTime, iPhone calls, Zoom, Teams, Slack, WhatsApp).
- **Notifications:** a flash for chosen apps or words, such as Messages, Slack or VIP Mail. Every rule picks its own pattern.
- **Meetings:**
  - a slow pulse 5 minutes before;
  - a faster pulse at 1 minute;
  - a double blink at the start.
  - All-day, cancelled and declined events are skipped.
- **On Air:** a steady glow while any app uses the microphone or camera.
- **Charging light:** breathes while charging, holds steady when full, and blinks at 10% battery.
- **Command finished:** a blink when a long Terminal command ends; success and failure blink differently.
- **Focus timer:** the logo dims across a focus session, blinks when it ends, then breathes through the break.

**Automation:**

- The `halo` command.
- `halo://` links.
- Shortcuts actions: Flash Logo, Set Logo Brightness, Set Logo Mode, Turn Logo On or Off, and Blink Morse Code. Use them from Focus modes, time-of-day automations or Home Assistant.

**Patterns:** a pattern editor for your own blink sequences, with a Morse code generator.

## Requirements

- A MacBook Pro with the illuminated lid logo (PROLED XDR display).
- macOS 27 or later.
- To build it: Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

On a Mac without the logo LED, Halo says so and does nothing.

## Build and run

```sh
Tools/build.sh                 # builds build/Halo.app
open build/Halo.app
```

Move `Halo.app` to `/Applications` before you connect agents, because the hooks point at the app's location. If you move the app later, Halo repairs the hooks the next time it starts.

To work in Xcode, run `xcodegen generate` and open `Halo.xcodeproj`. The project is generated from `project.yml` and isn't committed.

**Signing.** The project signs to run on this Mac only. macOS ties permissions such as Microphone, Accessibility and Calendar to the signature, and an ad-hoc signature changes with every build, so you'd have to grant them again after each rebuild. To avoid that, add your Apple ID in Xcode → Settings → Accounts and set `DEVELOPMENT_TEAM` in `project.yml`.

## Permissions

Halo asks for a permission only when you turn on the feature that needs it.

| Feature | Permission | What Halo does with it |
| --- | --- | --- |
| Mic | Microphone | Measures loudness as sound plays. Nothing is recorded or stored. |
| Music | System Audio Recording | Measures beats and loudness of what your Mac plays. Nothing is recorded or stored. |
| Calls, Notifications | Accessibility | Reads the text of notification banners on screen, matches it against your rules, then forgets it. |
| Meetings | Calendar | Reads start times and your response to each invitation. |
| On Air, Battery, Load, Agents, everything else | None | — |

Halo makes no network connections.

## Agents

Open Settings → Agents and click **Connect** for Claude Code, Codex, or both.

- Halo adds hook entries to `~/.claude/settings.json` (Claude Code) or `~/.codex/hooks.json` (Codex).
- Those entries run `Halo.app/Contents/Helpers/halo hook`, which passes each event to Halo over a private socket. It finishes in a few milliseconds and never blocks the agent, even when Halo isn't running.
- Halo saves a `.halo-backup` copy before changing either file. **Disconnect** removes only Halo's entries, leaving the file byte-for-byte as it was.
- In Codex, run `/hooks` once after connecting, then trust Halo's hooks.

Then switch to **Agents** mode. The logo shows the busiest session across every running agent:

| State | When | Light |
| --- | --- | --- |
| Working | The agent is thinking or running tools. | Quick breathing. |
| Waiting | The agent has answered and you're at the keyboard. | A soft glow. |
| Needs you | There's a permission prompt, or the agent finished while you were away (30 s or more idle). | Double blinks until you come back. |

## Command line

Install the command from Settings → Automation, or link it yourself:

```sh
sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/Halo.app/Contents/Helpers/halo /usr/local/bin/halo
```

```
halo on | off | toggle
halo level 40                 # 0–100
halo mode breathe             # steady, breathe, battery, mic, music, agents, load
halo flash "Double blink"     # see `halo patterns`
halo morse "sos"
halo done --exit $?           # blink success or failure, e.g. at the end of a CI script
```

To blink after any Terminal command that runs 20 seconds or longer, add this to `~/.zshrc` (or the `bash` version to `~/.bashrc`):

```sh
eval "$(halo shell-init zsh)"
```

Set `HALO_MIN_SECONDS` to change the threshold.

**Links** work from anywhere that opens URLs, such as a browser, Raycast, Home Assistant or `open`:

```
halo://flash?pattern=Double%20blink
halo://level?value=40
halo://mode?name=music
halo://toggle      halo://on      halo://off
halo://morse?text=hi
```

## How it works

macOS drives the logo LED through `corebrightnessd`. Halo talks to it as an ordinary client:

- **On and off.** Halo writes `LEBacklightMode` (0 or 2). This is the same setting as Apple's `defaults write com.apple.CoreBrightness LEBacklightMode`, which is why Off survives quitting.
- **Brightness.** Halo writes a flat brightness curve, then re-applies the screen's current brightness so macOS picks up the new curve. The screen itself doesn't change.
- **Effects.** Blinks, breathing and beats come from switching the light off and on with a tuned fade.

Halo saves Apple's original curves the first time it runs. It puts them back when you quit, after a crash (on the next launch), and from Settings → Diagnostics → **Restore Apple defaults**.

The research behind this is in [`docs/logo-api-notes.md`](docs/logo-api-notes.md).

## If something goes wrong

- **Logo stays off after you remove Halo:**
  `sudo defaults delete com.apple.CoreBrightness LEBacklightMode`
- **Logo stuck at one brightness after you remove Halo:**
  `swift Tools/logo-probe.swift restore` (from this repository)

## Experimental

- **Keep glowing when closed and Sleep light.** These tell macOS the lid is open while the logo should stay lit, and use a power-management call to delay lid sleep. Both need testing on each macOS release. Diagnostics shows whether macOS accepted the sleep override.
- **Calls and notifications.** These depend on how Notification Center lays out its banners, which can change between macOS versions.

## Development

```sh
cd HaloKit
swift test          # engine, patterns, agents, hook installer, music analysis
swift build         # library, CLI and app sources
```

- **`HaloKit/Sources/HaloShared`:** messages, patterns and the socket client. Shared by the app and the CLI.
- **`HaloKit/Sources/HaloKit`:** everything else that isn't UI: the logo driver, light engine, effects, audio analysis, agents, alerts and system monitors.
- **`HaloKit/Sources/HaloApp`:** the SwiftUI menu bar app and its Shortcuts actions.
- **`HaloKit/Sources/halo`:** the `halo` command.
- **`Tools/logo-probe.swift`:** the command-line probe used to work out the private API.
- **`Halo/AppIcon.icon`:** the app icon. Edit it in Icon Composer, which comes with Xcode.

Debug builds can draw the menu and every Settings page to PNG files, which is handy for checking layout: `build/Halo.app/Contents/MacOS/Halo --snapshot <folder>`.

### Releasing

`Tools/release.sh` builds Halo, signs it with a Developer ID, sends it to Apple for notarization, staples the ticket and writes `build/release/Halo-<version>.zip`. The one-time setup (certificate and notarization credentials) is described at the top of the script.

```sh
Tools/release.sh
gh release create v1.0 build/release/Halo-1.0.zip --title "Halo 1.0"
```

## License

MIT. See [LICENSE](LICENSE).
