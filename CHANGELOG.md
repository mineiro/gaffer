# Changelog

Notable changes to gaffer, newest first.

This file is the **canonical** record: GitHub release notes are extracted
directly from the section matching the tag via `.github/release-notes.sh`.

Versions follow [semantic versioning](https://semver.org). While gaffer is
below 1.0 the minor slot carries features and the patch slot carries fixes.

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
