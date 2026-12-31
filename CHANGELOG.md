# Changelog

Notable changes to gaffer, newest first.

This file is the **canonical** record: GitHub release notes are extracted
directly from the section matching the tag via `.github/release-notes.sh`.

Versions follow [semantic versioning](https://semver.org). While gaffer is
below 1.0 the minor slot carries features and the patch slot carries fixes.

## [Unreleased]

- Homebrew and Nix now offer a preview channel starting with 0.4.0-rc.1. Use `mineiro/tap/gaffer@preview` and `mineiro/tap/gaffer-app@preview` on Homebrew, or `#gaffer-preview` and `#gaffer-app-preview` on Nix. Preview follows alpha, beta, RC and final releases. The default packages stay on stable. [Switch the daemon and clients together](https://github.com/mineiro/gaffer#switching-channels).

## [0.4.0-rc.1] — Rehearsal

This is the first release candidate for 0.4.0. [0.3.0](https://github.com/mineiro/gaffer/releases/tag/v0.3.0) remains the stable release on GitHub, Homebrew and Nix.

**Try it offline:** on macOS, open the disk image and run `"/Volumes/Gaffer/Gaffer.app/Contents/MacOS/gaffer-gui" --demo-glow` from Terminal. On Linux, extract the `gaffer-app-linux` archive for your CPU and run `./bin/gaffer-gui --demo-glow`. Press **V**, select a fixture, edit B and scrub the fade. This demo never connects to your desk.

Please [report issues](https://github.com/mineiro/gaffer/issues/new) with your OS, Gaffer version and steps to reproduce. We especially welcome feedback on Compare in different terminals, real Litra Glow hardware and Linux Vulkan rendering.

### Rehearsal

- Press **V** in Studio or **v** in the terminal to compare the live mix with a saved scene or a private draft. Edit B, [scrub a simulated fade](assets/fixtures/rehearsal.png) and review the final output. Previewing leaves lights, scenes, history and configuration untouched.
- **Safe Apply** commits final B as one undoable move. Choose **Apply B…** then **Apply live**, or press **a** then **y** in Compare. **Esc** cancels the confirmation. Master, Solo, Blackout and saved scenes stay unchanged.
- Rehearsal and Compare can use the desk’s Hand settings, cut directly to B or fade over 800 ms, 2 s or 5 s. Choose the curve and whether instruments start together or in turn. Custom timing belongs to one review and leaves saved scenes and preferences untouched.
- The daemon rejects expired reviews, changed inputs and unavailable members before changing the desk. A rejected draft stays open for another review. After a lost reply, clients check the receipt without replaying the move.
- Reviews show link modes, reference lights, offsets, device limits and last reports. A missing, hidden or offline member holds affected groups at their current output while independent lights can still be previewed.
- IPC v2 adds `DeskSnapshot.can_plan_scene`, `can_apply_review` and `can_time_review`. `PlanScene` returns a `SceneReview`; an empty name starts from the mix. `ApplyReview` consumes a single-use ticket and `CheckReview` checks a receipt or cancels an unused ticket. Older daemons retain limited swatch comparison.
- **Upgrading from 0.3.0:** update the clients and restart the updated `gafferd` to enable editing, timing and Safe Apply. The 0.3.0 CLI still works with the new daemon.

### Terminal desk

- The bottom row shows Master, projected light count or Solo, and all five Hand switches by name. Wide desks add a color meter for each fixture. Press **?** for shortcuts, then **Tab** for panel and Compare controls.
- `gaffer-tui` now tells you when high-resolution previews are unavailable and suggests how to get them. Press **d** to hide the notice for this session or **?** on the desk to see the detected mode. Explicitly disabling images keeps the notice hidden.

### Studio

- The Mixer, Devices, Rehearsal and Inspector show [3D fixtures](assets/fixtures/studio.png) that light up with the mix. The [gallery](assets/fixtures/README.md) includes the Logitech Litra Glow and Elgato Key Light MK.2, Key Light Air, Key Light Mini, Key Light Neo, Ring Light and Light Strip Pro. Other lights use a generic panel or strip. Drag an Inspector model to turn it or click to reset the view.
- [Devices](assets/fixtures/devices.png) shows the online count above the list. Select a row to inspect a light. Offline lights retain their last known details and the **Hide Light** or **Show Light** action.
- Devices distinguishes failed output changes from the light’s last report and marks missing readings **Unconfirmed**. Low battery and weak Wi-Fi warnings stay visible in narrow windows.
- Try `gaffer-gui --demo-glow` to mix the two lights independently without a daemon or hardware. The original `--demo` keeps its linked Elgato pair.
- The Glow temperature slider uses 100 K steps up to 6500 K. Its Inspector shows the target in lumens, distinguishes the powered 20 lm minimum from Blackout, and lists the lamp’s report separately.

### Experimental hardware

- [Logitech Litra Glow](docs/litra-glow.md): opt in with `gafferd --experimental-litra-glow` for one connected USB light on macOS or Linux. The driver sets power, brightness and 2900–6500 K white temperature, then queries the lamp for confirmation. It is simulator-tested and awaits physical verification.
- `gafferd --diagnose-litra-glow` queries the light without changing its settings. [Hardware owners can report results](CONTRIBUTING.md#driver-maturity) without sharing serial numbers, addresses or logs.

### Contributors

- [Fixture authoring guide](assets/fixtures/README.md): build an original model in Blender with Baku and export it to Blood. Gaffer builds and runs without Blender.
- `gafferd` now routes device I/O through [native Blood drivers](packages/daemon/driver.blood). The opt-in `--sim-panel ID=PATH` and `--sim-litra-glow PATH` drivers exercise a write-only binary panel and a USB report simulator alongside Elgato HTTP. Elgato remains the only hardware enabled by default.
- IPC stays at v2. Use `online` for reachability. A successful write without state feedback leaves `reported` absent, as does a group with any unconfirmed online member. An Elgato GET with no recognized light fields counts as a failed refresh.
- If a different light advertises a previously used address, Gaffer keeps the previous light offline until it reappears. Adding a static duplicate of a discovered endpoint now returns an error.
- [Request a device or start a driver](CONTRIBUTING.md) with anonymized examples. `make test-drivers` runs offline checks against the lighting engine.
- The CLI mock daemon and simulator checks now run in Blood. Use `make e2e` to build and test, or `blood run gaffer.tools.e2e.main -- PATH_TO_BINARIES` to test an existing build. Linux release builds use `unzip` to extract the verified wgpu-native archive.
- Numbered alpha, beta and RC builds use the full release workflow. They appear as GitHub prereleases and leave the stable downloads, Homebrew and Nix unchanged.

## [0.3.0]

### Breaking change: upgrade the daemon and clients together

Gaffer now uses **IPC v2**. Install 0.3.0 for `gafferd` and every client you use, then restart the daemon. Run `gaffer daemon status` to confirm `protocol 2`. Studio can display a 0.2.0 snapshot, but Master, Solo, shared Blackout and Studio scene operations require the new daemon.

Master, Solo, Blackout and undo history live in the running daemon. Quitting the app leaves them active. A fresh daemon starts with the levels left on the lights. If shared output is active, save a scene before restarting and recall it afterward to recover the underlying mix. You can also run `gaffer output reset` **before** restarting, which **may turn lights on**.

For scripts, `gaffer list` still reports the underlying faders. When shared output is active, the group entry in `gaffer list --json` and `gaffer watch --json` also includes `masterScale`, `soloId` and `blackout`. The CLI command `gaffer blackout` still switches off the underlying mix; `gaffer back` undoes that change.

### Added

- **Studio** is the default desktop layout. Mix lights with vertical faders, compare key and fill in the simulated preview, and review changes before updating a scene. The Light and Dark previews follow the mix. Balance previews changes until you choose **Apply**.
- **Quick Find** searches scenes, lights and actions, and accepts commands such as `1 60% 3200K`. **Devices** brings discovery, connection status and accessory settings together.
- **Shared output and undo/redo** in `gafferd`. Master, Solo and Blackout preserve fader levels and gang offsets. Use `gaffer output` to inspect the mix and `gaffer output reset` to clear all three controls in one move. Reset can turn lights back on.
- Classic and Mini Desk show shared output. The live TUI uses **B** for Blackout/Restore and **X** for reset. Waybar and SketchyBar report effective output. MCP adds `reset_output`.
- **Terminal scene comparison** is read-only. Press **v** on the desk or **Tab** in Scenes to compare levels, colors, links, projected output and hardware reports. Press **w** for a movable wipe.
- **High-resolution terminal previews** use Studio’s lighting renderer and turn on automatically in direct Ghostty and Kitty sessions. Compare falls back to character cells or numbers. `--no-images` skips graphics detection.

### Changed

- Settings remembers the choice between Studio and Classic. `--classic` and `--studio` override the layout for one launch. Demo and snapshot runs leave that preference untouched.
- Studio recalls online lights, protects partially offline gangs and preserves offline levels when updating a scene. A failed configuration write leaves the scene library unchanged. Deleting a scene requires confirmation in the GUI.
- On macOS the menu bar extra keeps Gaffer available after the last window closes. Reopen from the Dock, Mini Desk or **Show Gaffer**. **⌘Q** quits the app.
- **Intel Macs:** Nixpkgs 26.11 dropped `x86_64-darwin`. The flake now lists only targets supported by its Nixpkgs input. Intel builds remain available through Homebrew and GitHub Releases.

### Fixed

- Linux draws control icons directly, including power, search, navigation and battery indicators. Chinese, Japanese and Korean labels use Noto Sans CJK when installed.
- Homebrew on Linux can install the CLI and daemon without a macOS version check.
- The Linux Nix package no longer installs a launcher for a missing `gaffer-gui`. The separate desktop archive includes the launcher and icons.
- Rapid fader moves no longer queue a long series of outdated writes ahead of Blackout on slow lights. Each light finishes its current write before taking the latest change.
- Devices distinguishes connectivity from output during Solo, Blackout and Master adjustments. Long labels leave room for controls in the inspector, Mini Desk and Classic gangs.

## [0.2.0] — 2026-12-27

### Added

- **Global macOS hotkeys**: system-wide **`⌥⇧⌘G`** (toggle Pop-Out Mini Desk) and **`⌥⇧⌘B`** (toggle Blackout / Restore) work from any app (Zoom, OBS, Keynote) and transfer seamlessly to Mini Desk if the main window is closed; toggleable in **Settings**.
- **Open at Login (macOS)**: native `SMAppService.mainAppService` integration in **Settings** and the **Menu Bar Extra**, with System Settings approval handling when needed.
- **Prebuilt Linux GUI release archives**: `gaffer-app-linux-{x86_64,arm64}.tar.gz` built with Clang 19 + statically linked `wgpu-native` (`v29.0.1.1`), `.desktop` entry, hicolor icons, and license notices, verified and attested alongside the static musl CLI/daemon archives.
- **Optional release names**: `scripts/release.sh VERSION [NAME]` (`git release VERSION [NAME]`) stores an optional single-line release title (`vVERSION — NAME`) in the annotated tag subject for GitHub Releases, falling back cleanly to `vVERSION`.

## [0.1.2] — 2026-12-27

### Added

- **About Gaffer**:
  - Native macOS **About Gaffer** item at the top of the **Gaffer** menu and in the **Menu Bar Extra**, wired to macOS's standard About panel with `Gaffer.icns`, version, copyright, and bundled `Credits.html`.
  - Accessible from the **Settings** popover on both macOS (native About panel) and Linux (frosted modal **About Gaffer** sheet).

## [0.1.1] — 2026-12-27

### Performance

- **Zero idle CPU and GPU in `Gaffer.app`**: gated the 1 Hz `.Tick` timer so it only runs while a toast is expiring or an offline desk is waiting to reconnect, and replaced the 1-second macOS theme/accent/Reduce-Motion poll with event-driven `NSDistributedNotificationCenter` / `NSWorkspace` observers. Idle Metal GPU usage drops from `0.34%` (`1 FPS`) to **`0.00%` (`0 FPS`)**, and idle CPU drops to **`~0.01%`**.
- **~20% lower active Metal GPU time during slider drags**: tuned butt-capped spectrum strip density (`72` strips for Hue, `44` strips for Kelvin/Saturation; pixel RMS `0.14–0.27 / 255` parity across all 12 Metal snapshots), cutting 60 Hz continuous drag GPU usage from `24.5%` (`3.96 ms/frame`) to **`19.1%` (`3.18 ms/frame`)**.

## [0.1.0] — 2026-12-27

Initial cross-platform release written in **Blood `0.0.25`** for **macOS 15+ (Apple Silicon & Intel Universal)** and **Linux**.

### Added

- **Workspace & Core (`gaffer.core`, `gaffer.ipc`, `gafferd`)**:
  - 8 capability-checked Blood packages (`gaffer.core` has `caps: []`, zero I/O) with 420 unit/integration tests and a live simulator E2E suite.
  - Single-owner `std.sys.Poll` daemon (`gafferd`) with RFC 6762 mDNS discovery (UTF-8 safe `\DDD` unescaping), pure-Blood HTTP/1.1 Elgato client (no redirects, 1 MiB body limit), 3-strike offline hysteresis, exponential push retries with flight cancellation, `settings_seq` staleness guards, and atomic non-destructive TOML config persistence.
  - Local NDJSON Unix-domain socket IPC (`0600` in user-owned directory) plus a pure-Blood Linux D-Bus session bus adapter (`io.mineiro.gaffer`) and systemd/LaunchAgent service definitions.
  - **Elgato Control Center 1.9.2 parity** across 11 board types (`53`, `54`, `57`/`70`, `200`, `201`, `202`, `204`, `205`, `206`, `210`, `214`) with graceful CCT fallback for future models: CCT + HSV/RGB (`#rrggbb`, `hue:`, `sat:`), `/elgato/battery-info`, `/elgato/lights/settings` (power-on behavior, Mini Studio Mode bypass & energy saving, Neo/Air MK.2 LED indicators, MK.2/Neo remote info), manual static IP devices, rename, and hide/unhide.
  - **The Hand** natural dimmer physics (`tungsten`, `fade`, `soft-switch`, `in-turn`, `nod`), offset & mirror gangs, scenes, and desk undo (`back`).
- **Native Studio Lighting Desk (`gaffer-gui` / `Gaffer.app`)**:
  - Metal (macOS) & Vulkan/wgpu (Linux) native GUI with neutral charcoal Dark & high-contrast Light themes following live OS appearance, accent color, and Reduce Motion.
  - Unified `20pt` capsule brightness, Kelvin, and HSV spectrum sliders with zero-jump thumb grab, `Shift` `0.25×` fine drag, scroll-wheel nudging, 5-preset Kelvin detents with trackpad haptic alignment ticks, single-step per-drag undo, VoiceOver range accessibility, and live desired-vs-confirmed fade markers.
  - Draggable lettered `L`/`R` gang flags with inline member trims, split click-to-type numeric readouts, selection-following Inspector with Pin/Close/inline rename, anchored popovers, 5-curve **The Hand** sheet, and an offline five-accessory **Demo Studio** mode.
  - **Pop-Out Mini Desk (`⇧⌘M`)**: `340pt` always-on-top `NonActivating` `FloatingPanel` that floats over Zoom, OBS, and Keynote without stealing focus.
  - **Native macOS Menu Bar & `NSStatusBar` Menu Bar Extra**: Desk, dynamic Cue (`⌘1`–`⌘9`), and View menus plus live Menu Bar Extra with rig status, Blackout/Restore, Master presets, cue recall, and Mini Desk toggle.
- **CLI, TUI, MCP Server & Simulator**:
  - `gaffer` CLI (`list`, `set`, `on`/`off`/`toggle`, `identify`, `info`, `settings`, `link`, `unlink`, `scene`, `back`, `blackout`, `option`, `rescan`, `device`, `watch` with `--sketchybar`/`--waybar`/`--json`, `daemon`, `completions`).
  - `gaffer-tui` full-screen interactive terminal lighting desk.
  - `gaffer-mcp` stdio MCP server (22 strict-schema tools, 3 resources, prompts).
  - `gaffer-sim` 5-accessory HTTP + mDNS hardware simulator for hardware-free testing.
  - Custom 3D GPU-rendered **Gaffer** icon (`assets/icon/Gaffer.icns` + Linux hicolor PNGs).
- **Distribution & Security**:
  - Universal signed & notarized `Gaffer.app` (`.dmg` + `.zip`), static musl Linux & macOS CLI/daemon tarballs, GitHub Build Provenance Attestations, Homebrew Formula + Cask, and Nix flake + NixOS module.
