# gaffer

> The gaffer is the crew chief who runs the lights on a film set.

A cross-platform **macOS and Linux** studio lighting daemon written in **Blood `0.0.25`**, plus a native GPU desktop app (`gaffer-gui`), terminal lighting desk (`gaffer-tui`), scriptable CLI (`gaffer`), Model Context Protocol server (`gaffer-mcp`), and multi-accessory hardware simulator (`gaffer-sim`).

<p align="center">
  <img src="assets/icon/gaffer-hero.png" alt="Gaffer icon" width="220" />
</p>

```console
$ gaffer list
NAME                    STATE    BRIGHT  COLOR  INFO
Elgato Key Light Left   on          65%  4400K  192.0.2.10  ⧉ offset +0  -48 dBm
Elgato Key Light Right  on          50%  4400K  192.0.2.11  ⧉ offset -15  -54 dBm
Elgato Key Light Mini   on          40%  4200K  192.0.2.12  92% AC  -50 dBm
Elgato Light Strip Pro  on          80%  #ff6600  192.0.2.13  -61 dBm
Elgato Key Light Neo    on          77%  5200K  192.0.2.14  -45 dBm
All Lights              on          62%  4550K  5 of 5 online
```

## Why a daemon

Because light state should outlive a window. A GUI that owns discovery loses everything when you close it, and every new client — a hotkey, a status bar, an AI agent over MCP, a TUI, or a desktop app — has to re-implement mDNS and the Elgato protocol from scratch.

`gafferd` owns discovery, hardware I/O, gangs, scenes, and dimmer physics. Every UI connects over a Unix-domain socket. On Linux the daemon also claims a session bus name for D-Bus activation.

## Supported Platforms & Accessories

- **Operating Systems:** **macOS 15+ (Apple Silicon & Intel Universal)** (LaunchAgent + native Metal `Gaffer.app` + Pop-Out Mini Desk + Menu Bar Extra + SketchyBar watch) and **Linux** (systemd user unit + D-Bus activation + Waybar watch + Vulkan/wgpu GUI).
- **Elgato Accessories** (capability table derived from Elgato Control Center 1.9.2 board types, with graceful CCT fallback for unknown future hardware):
  - Key Light (`53`), Key Light Air (`200`), Key Light MK.2 (`205`), Key Light Air MK.2 (`214`), Key Light Neo (`210`)
  - Key Light Mini (`202`) & Ring Light Air (`204`) — live `/elgato/battery-info`, Studio Mode (`bypass`), Energy Saving thresholds
  - Ring Light (`201`)
  - Light Strip (`57`/`70`), Light Strip Pro (`206`), Eve Light Strip (`54`) — full CCT **and** HSV/RGB color control (`#rrggbb`, `hue:`, `sat:`)
- **Logitech Litra Glow** (experimental in 0.4): opt in with `gafferd --experimental-litra-glow` for one wired USB light. Power, brightness and white temperature have simulator coverage. [Help verify a real Glow](docs/litra-glow.md) with a read-only diagnostic.

**Have a different light?** [Tell us about your model](https://github.com/mineiro/gaffer/issues/new?template=device.yml)
or [contribute a driver](CONTRIBUTING.md). You can volunteer to test, share
an anonymized device reply, or start with one offline protocol test.

## Workspace & Binaries

| Binary | Package | Role |
|--------|---------|------|
| `gafferd` | `packages/daemon` | Single-owner `Poll` daemon: RFC 6762 mDNS, HTTP/1.1 Elgato client, 3-strike liveness, push retry/backoff, atomic non-clobbering TOML config, Unix IPC + Linux D-Bus |
| `gaffer` | `packages/cli` | Scriptable CLI (`list`, `set`, `on`/`off`/`toggle`, `info`, `settings`, `link`, `unlink`, `scene`, `back`, `output`, `option`, `device`, `watch`, `daemon`, `completions`) |
| `gaffer-tui` | `packages/tui` | Full-screen terminal desk (`pkg/tui`) with a live mixer, pixel previews and scene rehearsal |
| `gaffer-gui` | `packages/gui` | Native GPU app (`pkg/ui` + `pkg/ui/app` + `pkg/ui/kit`) — Metal on macOS, Vulkan/wgpu on Linux |
| `gaffer-mcp` | `packages/mcp` | Stdio MCP server (`pkg/mcp` + `pkg/mcp/stdio`) with 23 strict-schema tools, 3 resources (`gaffer://desk`, `gaffer://scenes`, `gaffer://options`), and prompts |
| `gaffer-sim` | `packages/sim` | Cross-platform 5-accessory Elgato HTTP + mDNS simulator with fault/offline/battery injection for hardware-free testing |

Pure libraries: `gaffer.core` (`packages/core`, `caps: []`, zero external deps) and `gaffer.ipc` (`packages/ipc`, shared NDJSON Unix-socket protocol & client).

Drivers compile into `gafferd`. The [driver guide](CONTRIBUTING.md#connecting-a-tested-protocol) walks through the Elgato implementation and a simulated write-only panel. The [generator](CONTRIBUTING.md#write-an-adapter) and [end-to-end tests](packages/tools/e2e.blood) live in `packages/tools` and stay out of release archives.

## Install

**Stable** is the default on [GitHub Latest](https://github.com/mineiro/gaffer/releases/latest), Homebrew and Nix.

**Preview** follows numbered alpha, beta and RC builds, then the final release and the next development cycle. It starts with [0.4.0-rc.1 — Rehearsal](https://github.com/mineiro/gaffer/releases/tag/v0.4.0-rc.1). To try [private scene drafts](#rehearsal) without changing your installation or connecting to your lights, use `--demo-glow` from the release download.

Choose one channel for the app and CLI. Both channels use the same commands, `Gaffer.app`, daemon socket and configuration. [Switching channels](#switching-channels) requires stopping the old daemon.

### Homebrew (macOS & Linux)

Stable:

```sh
brew install mineiro/tap/gaffer            # CLI, daemon (with brew services), TUI, MCP, simulator
brew install --cask mineiro/tap/gaffer-app # Signed, notarized universal Gaffer.app (macOS 15+)
```

Preview:

```sh
brew trust --formula mineiro/tap/gaffer-preview  # Homebrew 7: once before using the alias
brew install mineiro/tap/gaffer@preview
brew install --cask mineiro/tap/gaffer-app@preview  # macOS 15+
```

`gaffer@preview` is an alias. Homebrew 7 requires explicit trust for the underlying formula when using an alias. For a one-command CLI install, use `brew install mineiro/tap/gaffer-preview` directly. Both spellings install the same `gaffer-preview` formula and service. The app cask works on its own.

### Nix

The pinned Nixpkgs supports Linux and Apple silicon Macs. On an Intel Mac, use Homebrew or download the universal app and `gaffer-macos-x86_64.tar.gz` from [Releases](https://github.com/mineiro/gaffer/releases).

Stable:

```sh
nix profile add github:mineiro/gaffer              # CLI, daemon, TUI, MCP, simulator
nix profile add github:mineiro/gaffer#gaffer-app   # Gaffer.app (macOS)
```

Preview:

```sh
nix profile add github:mineiro/gaffer#gaffer-preview
nix profile add github:mineiro/gaffer#gaffer-app-preview  # macOS
```

On NixOS, import `nixosModules.gaffer` and set `services.gaffer.enable = true` to register the systemd user unit and D-Bus activation. Set `services.gaffer.autoStart = true` to start it at login, or run `systemctl --user start gaffer.service` before opening a client. If the socket is unavailable, clients can launch a standalone daemon. Lighting commands use the socket; D-Bus handles service activation only.

With the flake’s default overlay, `services.gaffer.package` defaults to `pkgs.gaffer`. Set it to `pkgs.gaffer-preview` to follow preview.

### Switching channels

1. [Save your mix](#shared-output-and-upgrades) if needed. Quit the clients and stop the running daemon. For a Homebrew service, use `brew services stop gaffer` or `brew services stop gaffer-preview`. For a standalone daemon, use `gaffer daemon stop`.
2. Remove only the packages you installed. For example, to leave stable, use `brew uninstall gaffer` and `brew uninstall --cask gaffer-app`, or `nix profile remove gaffer gaffer-app`. Skip `--zap` to keep your settings.
3. Install the matching packages from the other channel. If you use Homebrew services, start the new service with `brew services start gaffer-preview` or `brew services start gaffer`. Otherwise the next client can start the daemon.

### Linux Desktop App (Prebuilt)

The Linux desktop archive contains the GUI, a `.desktop` entry, hicolor icons and license notices. It links `wgpu-native` statically. Install the matching `gafferd` with Homebrew, Nix or the `gaffer-linux-<arch>.tar.gz` archive. For example, download both x86_64 archives from the same [release](https://github.com/mineiro/gaffer/releases) and unpack them into `~/.local`:

```sh
mkdir -p ~/.local
tar -xzf gaffer-linux-x86_64.tar.gz -C ~/.local ./bin
tar -xzf gaffer-app-linux-x86_64.tar.gz -C ~/.local
```

On ARM64, replace `x86_64` with `arm64` in both filenames. The app draws its own control icons on Linux. For Chinese, Japanese or Korean light and scene names, install Noto Sans CJK. Check that `fc-match "Noto Sans CJK JP"` finds that family.

### Build & Test From Source

Requires **Blood `0.0.25`** and **Clang 16+** (on macOS, Xcode Command Line Tools).

```sh
scripts/check                              # fetch, typecheck, lint, run tests & verify the lockfile
scripts/audit.sh                           # gitleaks, shellcheck, actionlint & zizmor
make test-drivers                          # offline device profiles and protocol samples
make build                                 # builds all 6 binaries into build/release/
make e2e                                   # builds all clients and runs 24 live simulator checks
```

### macOS

```sh
scripts/app.sh --universal                 # builds universal build/Gaffer.app (arm64 + x86_64)
make install-macos                         # installs binaries to ~/.local/bin, LaunchAgent, and Gaffer.app
open build/Gaffer.app
```

### Linux

```sh
make install-user                          # installs to ~/.local, systemd user unit, D-Bus activation, .desktop & icons
# or staged packaging:
make DESTDIR=/tmp/root PREFIX=/usr install
```

## Studio desktop

<picture>
  <source media="(prefers-color-scheme: light)" srcset="assets/studio/light.png" />
  <img src="assets/studio/dark.png" alt="Studio mixer with five vertical lighting channels, a Master fader and a simulated key and fill preview" />
</picture>

`gaffer-gui` opens the Studio mixer by default. To try it without connecting to the daemon or touching any lights:

```sh
./build/release/gaffer-gui --demo
./build/release/gaffer-gui --demo --light
./build/release/gaffer-gui --demo --classic
./build/release/gaffer-gui --demo-glow
```

**New in 0.4:** `--demo-glow` puts a warm Elgato Key Light MK.2 beside a cool Logitech Litra Glow. The two faders move independently. The regular `--demo` keeps the linked Elgato pair. Both demos work without hardware.

Click a fixture above its fader to open the [3D Inspector](assets/fixtures/studio.png). Drag the model sideways to see the [rear controls and mount](assets/fixtures/inspector.png), use the arrow buttons for 30° steps, or click the model to reset the view. On short windows, use **…** to open the Inspector. The models also appear in **Devices** when space allows.

The [fixture gallery](assets/fixtures/README.md) includes the Logitech Litra Glow and six Elgato models: Key Light MK.2, Key Light Air, Key Light Mini, Key Light Neo, Ring Light and Light Strip Pro. Other revisions use a generic panel or strip.

The diffuser follows the requested output, including Master, Solo and Blackout. Offline fixtures go dark. A powered Glow at 0% still emits its 20 lm minimum; use its power switch to turn it off. The Glow Inspector shows the target in lumens and, on a live desk, the lamp’s last report separately.

Studio follows the system theme by default. In **Settings** you can switch themes, hide the preview, change the accent, or choose **Use Classic** for horizontal faders. Classic has **Switch to Studio** in its settings.

Gaffer remembers the layout you choose in Settings in `$XDG_CONFIG_HOME/gaffer/gui-layout` (default `~/.config/gaffer/gui-layout`), separately from the daemon’s `config.toml`. Use `--classic` or `--studio` to override it for one launch. Demo and screenshots leave the saved preference alone.

On macOS, `make macos-app` builds a locally signed bundle. Run `open -n build/Gaffer.app --args --demo` to try it. With **Menu Bar extra** enabled, closing the last window leaves Gaffer running. Click the Dock icon or choose **Show Gaffer** in the menu bar to reopen the desk. **⌘Q** quits the app.

### Mix a scene

- Drag a fader, scroll over it, or click the percentage to type a level. Hold **Shift** for fine motion. Hold **Option** (Linux: **Alt**) while dragging to trim one linked light and teach the group its new offset.
- The fader cap shows the chosen level. The dots and **out** readout show the scaled output. **Master** scales the whole mix, **S** solos one light, and **Blackout** holds all lights off until **Restore**. The underlying levels and links stay intact. On narrower desks, page through the lights with the arrows; Master stays visible.
- Click the temperature or color to edit it. Open **…** for the Inspector, or select a row in [Devices](assets/fixtures/devices.png) with a click or **Tab** and **Enter**.
- **Devices** counts online lights at the top. A light can be online and switched **Off**. Each row shows the requested output after Master, Solo and Blackout. If a write fails, check **Target** against the last report in the Inspector. **Unconfirmed** means there’s no reading from the light.
- Select an **Offline** light to see the connection error and last known details. You can still hide or show it while Gaffer is connected to the daemon. Hardware controls return when the light reconnects.
- **Balance** compares the first two white lights. Pick a ratio or switch between **Current** and **Proposed** to see the lighting change smoothly. With Reduce Motion enabled, the preview updates instantly. Only **Apply** changes the lights. In the demo, applying **2:1** holds Key Left at 78% and trims Key Right to 39%.

  The matte sphere shows shading, the chrome sphere shows reflections, and color strips light the backdrop. Light mode adds a pale bounce that fades with output. This illustration uses mixer values only. It has no camera or sensor input and cannot measure room exposure.
- **Changes** compares online lights with the active scene. Revert, update that scene, or save a new one. Studio recalls online lights and preserves offline lights’ saved levels during updates. If a linked group is partly offline, reconnect its members before a recall that would split the group or an update that would overwrite it.

Use **⌘** on macOS or **Ctrl** on Linux: **K** opens Quick Find (try `1 60% 3200K`), **S** saves a scene, **1–9** recalls a scene, **Z** undoes, **Shift Z** redoes, and **Shift M** toggles Mini Desk. Without a modifier, **1–9** selects a channel, **0** selects Master, **←/→** changes the level, **B** toggles Blackout, and **/** lists shortcuts.

### Rehearsal

Press **V** in Studio or choose **Rehearse** beside a saved scene. **A** follows the desk. **B** starts from a saved scene or the current mix. Try it offline with `gaffer-gui --demo-glow` or [see a draft at 40% of the fade](assets/fixtures/rehearsal.png).

1. Browse scenes with **←/→** or choose **From mix** (**M**). With no saved scenes, B starts from the mix automatically. In a mix draft, lights you leave untouched keep following A.
2. Select a fixture or choose **Edit B** (**E**) to change power, brightness, white temperature, or an HSV strip’s hue and saturation. Linked lights move together using B’s offsets.
3. Choose a **Transition**. **Hand** follows the desk’s motion settings. Click it or press **T** to cycle through **800 ms**, **2 s**, **5 s**, **Cut** and back to **Hand**. For a fixed fade, choose **Smooth**, **Linear** or **Ease out** with **C**, and **Together** or **In turn** with **S**.
4. Drag **Fade** to scrub a timed move. **0–9** samples 0–90% and **=** returns to the end. The clock includes any stagger. The table always shows the final settings and output.
5. Choose **Review** in the footer to see final B for the whole desk. If the fixture list is longer than the window, scroll through it to check every target. **Reset B** clears edits and timing and unlocks scene selection. **Esc** discards the private draft and exits.
6. On a live desk, choose **Apply B…** at 100% and then **Apply live**. **Esc** at the confirmation returns to the comparison with your edits intact. The demo stays in preview.

**Until you confirm**, reviewing and editing send no device commands and leave scenes, output controls, history and configuration untouched. Drafts are private to each window or terminal. Other clients can still change the desk.

**Apply** commits the final settings and links in one undoable move. It keeps Master, Solo, Blackout, Hand settings and saved scenes intact. An acknowledgement means the daemon accepted the move; individual devices still respond independently. Check **Last report** for hardware feedback.

**Timing applies once.** A custom fade schedules the steps you reviewed. **In turn** starts rising instruments first, spacing starts by 180 ms. Linked lights move together. The duration is per instrument; the clock shows the total including stagger. If a light is still moving when you confirm a custom fade, let it settle and review again. **Cut** sends the final output directly. Undo and redo use the desk’s normal Hand settings.

A write-only light without a known starting level goes straight to B on its first move. Network delays and firmware smoothing can affect what you see on the lamps. After a failed write, the daemon retries the final target directly. A daemon started with `GAFFER_REDUCED_MOTION=1` keeps its reduced-motion behavior and disables timing overrides.

The output columns account for Master, Solo, Blackout, Tungsten and device limits. A missing, hidden or offline member blocks changes across the affected current and proposed links. The preview holds those groups at A and still shows changes to independent lights. **Last report** is hardware feedback; **Unconfirmed** means the device is reachable without a reading.

If any light needed for B is unavailable, the whole Apply is blocked. Reconnect or unhide the light, or start a mix draft that leaves its group untouched. If the desk changes during confirmation or the review expires after two minutes, **Review again** keeps your edits. If the connection drops after confirmation, Gaffer checks the receipt without resending Apply. If you see **Apply unconfirmed**, inspect the live desk before deciding whether to apply again.

IPC v2 advertises `can_plan_scene`, `can_apply_review` and `can_time_review` separately. A planning-only daemon can preview drafts. Older daemons offer **Swatches only** comparison without link modes, references, offsets, editing or scrubbing. The daemon keeps up to 32 pending reviews and 32 successful receipts in memory. Restarting the daemon clears both.

### Shared output and upgrades

**Upgrading:** update the clients and `gafferd` together, then restart the daemon. A 0.3.0 daemon offers swatch comparison. To use private drafts, timing and Safe Apply, run a daemon with Rehearsal support. The 0.3.0 CLI still works with the new daemon. Studio needs IPC v2 for Master, Solo, shared Blackout and Studio scene operations. Classic retains its older scene commands.

| How you run `gafferd` | How to restart it after upgrading |
|---|---|
| Homebrew service | `brew services restart gaffer` (stable) or `brew services restart gaffer-preview` (preview) |
| systemd user service | `systemctl --user restart gaffer.service` |
| Standalone daemon | Quit the clients, then run `gaffer daemon stop` followed by `gaffer daemon start`. |
| Mac app only | Quit Gaffer with **⌘Q**, quit `gafferd` in Activity Monitor, then reopen the updated app. |

With the CLI installed, `gaffer daemon status` should show `protocol 2`.

Master, Solo, Blackout and undo history live in the running daemon. Switching layouts or quitting the GUI leaves them in effect. Scenes store the underlying mix. Before stopping the daemon, reset output or save a scene to recall afterward. A fresh daemon reads the power and brightness left on the hardware.

| Action | Effect |
|---|---|
| `gaffer output` | Show Master, Solo and Blackout. `gaffer list` shows the underlying faders. |
| **Restore** in Studio or **B** in the live TUI during Blackout | Lift Blackout while keeping Master and Solo. |
| `gaffer output reset`, **Reset output** in Quick Find, **Reset Output** in Classic, **X** in the live TUI, or MCP `reset_output` | Set Master to 100%, end Solo and lift Blackout in one undoable move. **Lights may turn on.** |
| `gaffer blackout` | Switch the lights off in the underlying mix. Use `gaffer back` to undo that move. |

While shared output is active, the final group entry in `gaffer list --json` and `gaffer watch --json` includes `masterScale`, `soloId` and `blackout`. IPC snapshots and MCP `list_lights` use `master_scale`, `solo_id` and `blackout`. The Waybar and SketchyBar indicators reflect the scaled output.

To render the demo screens in both themes without connecting to a daemon:

```sh
mkdir -p build/screens
./build/release/gaffer-gui --snapshot-dir build/screens
```

## Terminal desk

Try `gaffer-tui --demo` in a terminal at least 72 columns by 20 rows. The demo runs offline. Omit `--demo` to control your lights.

**New in 0.4:** the bottom row shows Master and how many online lights are projected to emit light. During Solo it shows the solo selection. On wide terminals, a colored bar shows each light’s output after Master, Solo and Blackout (`░` dark, `×` offline). Filtering the list leaves this overview intact. Click a Hand switch to toggle it, or press **o** to see what each switch does.

Press **?** or click **Shortcuts** (**Help** on smaller terminals). **Tab** or **←/→** switches between **Desk** and **Panels & Compare**. Press **Esc** or **?** to close the sheet.

Press **v** on the desk or **Tab** in Scenes to open **Compare**. Use **←/→** to browse scenes and **↑/↓** to inspect lights. Press **w** for a wipe, then **`,`** and **`.`** to move the divider. **Esc** discards any draft and returns to where you started. On the live desk, **F1–F9 recall scenes immediately**.

Compare uses the same [Rehearsal](#rehearsal) plan and confirmation rules as Studio. **Mix** and **Saved** or **Draft** show underlying settings. **Targets** shows final projected output. **Reported** shows the last hardware response.

| In Compare | Action |
|---|---|
| **m** | Switch between a scene and the current mix before editing. |
| **e** / **r** | Edit B / review the final draft. |
| **Space**, **−** / **+** | Toggle draft power or change brightness by 5 points. |
| **[** / **]**, **;** / **'** | Adjust white by 100 K or hue by 10°; adjust HSV saturation by 5 points. |
| **t**, **c**, **s** | Cycle transition duration, fade curve and start order. |
| **0–9**, **=** | Scrub a timed fade or jump to the end. |
| **x** | Reset B to its source. |
| **a**, then **y** | At the end of the preview, open Apply and confirm after the prompt appears. **Esc** cancels. |
| **r** after an error | Check an uncertain Apply or request a fresh review. |

For high-resolution previews in the Inspector and Compare, run `gaffer-tui` directly in Ghostty or Kitty. Gaffer asks the terminal to confirm Kitty graphics support while the desk opens. If the terminal declines or doesn’t answer within one second, Compare uses colored cells. Gaffer also uses cells inside tmux, GNU Screen and Zellij. Monochrome terminals show the numbers only.

In 0.4, a notice on the desk and in Compare tells you when high-resolution previews are unavailable. Press **d** or click **Hide** to dismiss it for this session. Press **?** on the desk to check the preview mode and the reason for any fallback. `--no-images`, a nonempty `NO_COLOR`, or `OPENTUI_GRAPHICS=0` skips both the graphics check and the notice.

## Quick Reference

```sh
# Control lights (CCT, brightness, power, or HSV/hex color on Light Strips)
gaffer on left 65% 4400k
gaffer set all -10%
gaffer on strip '#ff6600' 80%
gaffer set strip hue:+30 sat:90%
gaffer set strip 4200k                     # switches back to CCT automatically

# Gangs (offset or mirror)
gaffer link left right                     # learns current brightness difference
gaffer link --mirror left right            # snaps right onto left
gaffer link level left 55                  # drive gang by notional master level
gaffer link mode left offset               # switch gang mode
gaffer set --alone right 30%               # alt-drag: relearn offset without moving left
gaffer unlink left

# Scenes & Undo
gaffer scene save "on camera"
gaffer scene "on camera"
gaffer back                                # undo last desk move (gangs + values)

# The Hand (natural dimmer physics — all off by default)
gaffer option                              # tungsten, fade, soft-switch, in-turn, nod
gaffer option tungsten on
gaffer option fade on

# Accessory telemetry, hardware settings & manual devices
gaffer info mini
gaffer settings mini --studio-mode on --min-battery 20
gaffer settings neo --wifi-led 50
gaffer device add 192.168.1.50:9123 "Studio Key"
gaffer device rename left "Key Light"

# Status bars & automation
gaffer watch --sketchybar                  # macOS SketchyBar JSON stream
gaffer watch --waybar                      # Linux Waybar JSON stream
gaffer watch --json                        # NDJSON live desk snapshots
gaffer completions zsh                     # bash | zsh | fish
```

## Testing Without Hardware (`gaffer-sim`)

```sh
# Terminal 1: launch a simulated 5-accessory Elgato studio desk
./build/release/gaffer-sim --base-port 19123 --mdns-port 15353 --multicast

# Terminal 2: launch gafferd against the simulated mDNS port
./build/release/gafferd --mdns-port 15353

# Terminal 3: use CLI, TUI, GUI, or MCP live!
./build/release/gaffer list
./build/release/gaffer-tui
./build/release/gaffer-gui
```

## MCP Configuration

Point any MCP client (OpenCode, Claude Desktop, Cursor, etc.) at `gaffer-mcp`:

```json
{
  "mcpServers": {
    "gaffer": {
      "command": "gaffer-mcp"
    }
  }
}
```

## Licence

GPL-3.0-or-later.
