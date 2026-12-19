# Lid logo LED: private API notes (Step 0 spike, macOS 27.4, Mac17,13)

Everything below was found on a MacBook Pro with the PROLED XDR display. The probe is `Tools/logo-probe.swift`.
All of it uses private API and may change in any macOS update. LogoKit must check for each capability and degrade gracefully when one is missing.

## Hardware
- LED: IORegistry `bklb-backlight` (`AppleARMPWMDevice`, `pwm-backlight-control = 1`), parent `AppleS5L8920XPWM`. It is a white LED only.
- NVRAM: `bklb-backlight-enabled` (true or false) is used at boot and in Recovery. Client mode writes do **not** change it right away.
- Owner: `corebrightnessd` (root), `CoreBrightness.framework` → `CBLEManager` → `CBLEPWMContainer` →
  `CBLEPWMControlModule` + `CBLEPWMAutoBrightnessModule` + `CBLEPWMNitsMultiplier` + `CBLEPWMNitsRateLimiter`.

## Client access
`BrightnessSystemClient` (`init`, `copyPropertyForKey:`, `setProperty:forKey:`) works **without root** from an unsandboxed process.

| Key | R/W | Notes |
|---|---|---|
| `LEBacklightMode` | R/W | 0 = off, 2 = default. 1 is accepted but has no visible effect. Takes effect at once with a fade and persists after the process exits. |
| `LEPWMState` | R | `AppliedNits`, `FinalNits`, `DisplayNits`, `PWMNitsPreRestriction`, `NitsMultiplier`, `Factor`, `Lux`, `Min/MaxNitsRestriction`, `ChargerState` |
| `LEPWMBrightnessNitsMapping` | R/W | Maps display nits → logo nits as `[[x,y],...]`. **Saved to the daemon's defaults** (`_save_mapping_table_to_defaults`). Applied only on the next re-evaluation. |
| `LEPWMLuxToMaxNitsRestrictionMapping` / `...MinNits...` | R/W | Clamps by lux. Saved to defaults. Recomputed only on ALS (ambient light sensor) events or a container re-init. Defaults: max `[[0,180],[190,1000],[3.4e38,1000]]`, min `[[0,12.5],[190,150],[560,300],[1350,1000],[3.4e38,1000]]`. |
| `NitsMultiplier`, `Factor` | R only | Writes return true but are ignored. Factor is 0 or 1 (display/clamshell/mode gate). The multiplier is a charger-related scaling from the device tree. |
| `ClamshellUpdate`, `DisplayLogicalState`, `DisplayPowerStateEvent`, `ChargerState`, `LEPWMFactorFadeDuration`, `RampSpringProfile*` | W | Handled by `CBLEPWMControlModule`/`AutoBrightnessModule`. Use them to override the lid-closed or display-off gating. **Not yet verified with the lid closed.** |

Default `LEPWMBrightnessNitsMapping`:
`[[0,0],[0.1,12.5],[16.84,12.5],[34.12,28.62],[50,45.37],[69.11,65.52],[140,150],[300,300],[600,1000],[3.4e38,1000]]`

## Making a curve change apply
The auto-brightness module re-evaluates only on display-brightness or ALS events. Tested on 2026-12-18:
- Mode toggles, `ChargerState`, `DisplayLogicalState`, `DisplayPowerStateEvent`, `ClamshellUpdate` and `LEPWMFactorFadeDuration` do **not** re-apply the curve.
- **`DisplayServicesSetBrightness(display, currentValue)`** (DisplayServices.framework) with the *same* value triggers re-evaluation. The screen doesn't change, and the logo ramps to the new target with a time constant of about 0.15 s (80 → 30 nits in about 0.6 s). Downside: it goes through the user-brightness path, so it isn't suitable at 20–30 Hz.
- **`DisplayServicesSetBrightnessWithType(display, type, value)`** with type 0, 2 or 4 leaves the screen alone but re-initializes the logo container. It briefly starts from the default curve, re-reads the saved mappings, resets `Lux` to -1 and sets the restriction to 1000. Types 1 and 3 **change the screen brightness**, so never use them.
- Writing `DisplayNitsKey` sets the **screen** brightness, even after `DisplaySelect = DisplayTypeIcon`.

## Confirmed by eye (2026-12-18, `Tools/visual-test.sh`)
- **Blinks:** mode 0↔2 toggles with `LEPWMFactorFadeDuration` 0.1 s give crisp, distinct blinks. This is the primitive for alerts, calls, Morse and beat flashes.
- **Breaths:** the same toggles with a 2 s fade give smooth breathing. Breathe, the agent "working" pulse and the sleep light are built on it.
- **Steps:** flat brightness curves at 15, 60, 150 and 400 nits, each applied with a same-value poke, show clearly different levels. This is how Halo sets a steady brightness. Halo limits these writes to two a second.

## Keeping the Mac awake with the lid closed
`IOPMrootDomain`'s user client selector **12** is `kPMSetClamshellSleepState` (xnu `iokit/IOKit/pwr_mgt/IOPMLibDefs.h`: 9 = `kPMSetUserAssertionLevels`, 10 = `kPMActivityTickle`, 11 = `kPMGetSystemSleepType`, 12 = `kPMSetClamshellSleepState`). An earlier draft of the probe used 9, which is the admin-only assertion-levels call; it was never run. It isn't yet known whether macOS 27 allows selector 12 without root. Halo's Diagnostics tab shows whether the call was accepted.

## Still open
- Lid-closed glow via `ClamshellUpdate=0` and screen-off glow via `DisplayLogicalState`. Halo reports "lid open" while Keep glowing or Sleep light is on. This needs a test with the lid shut.
- The Breathe floor (how dim a breath gets) is tuned by fade length versus off-time. It may need adjusting by eye.
- Whether the same-value poke counts as a manual brightness change for auto-brightness learning. Halo keeps it at human rates, two per second at most.

## Recovery
- Logo stuck off: `sudo defaults delete com.apple.CoreBrightness LEBacklightMode`
- Curves: `swift Tools/logo-probe.swift restore` writes Apple's default curves back, resets the fade and applies them. Halo's Diagnostics → Restore Apple defaults does the same.
