# Repository Guidelines

gaffer is a cross-platform (**macOS and Linux**) studio lighting daemon written in **Blood `0.0.25`** for Elgato LAN accessories and opt-in experimental lights. It exposes them over a low-latency Unix-domain socket (plus a pure-Blood Linux D-Bus session bus adapter).

The daemon owns discovery, hardware I/O, gangs, scenes, and dimmer physics once; the CLI, TUI, GUI, status bars, and MCP server are thin clients.

## Project Structure & Package Organization

| Path | Package | Caps | Responsibility |
|------|---------|------|----------------|
| `packages/core/` | `gaffer.core` | `[]` | Pure logic, **zero dependencies, zero I/O**: mired/Kelvin & HSV/RGB/Hex color math, 11-board Elgato accessory capability profiles, `LightState`/`StatePatch`, fixed unit/selector parsing, group aggregation, links/gangs, scenes, The Hand motion planner, settings & battery models, text sanitization |
| `packages/ipc/` | `gaffer.ipc` | `[Env, Fs, Net, Clock, Process]` | Shared NDJSON Unix-domain socket protocol, DTOs (`DeskSnapshot`, `LightView`, `Request`, `SceneReview`, `Event`), auto-start `Client`, live `Subscription` |
| `packages/daemon/` | `gafferd` | `[Net, Fs, Env, Stdio, Clock, Random, Scheduler, Process]` + `ffi` | Single-owner `std.sys.Poll` daemon: pure-Blood HTTP/1.1 Elgato client, RFC 6762 mDNS browser (UTF-8 safe `\DDD` unescaping), 3-strike liveness + exponential push retries, non-destructive atomic TOML config, offloaded worker tasks, Unix IPC server, Linux D-Bus bridge |
| `packages/cli/` | `gaffer.cli` | `[Env, Fs, Net, Stdio, Clock, Process]` | Scriptable CLI (`gaffer`): full CCT/HSV control, gang level/mode/alone, `info`, `settings`, `device`, `watch` (`--waybar`, `--sketchybar`, `--json`), `daemon`, `completions` |
| `packages/tui/` | `gaffer.tui` | `[Env, Fs, Net, Stdio, Clock, Scheduler, Process]` + `ffi` | Full-screen interactive terminal lighting desk (`gaffer-tui`) built with `pkg/tui` |
| `packages/gui/` | `gaffer.gui` | `[Env, Fs, Net, Stdio, Clock, Process]` | Native GPU desktop app (`gaffer-gui`) built with `pkg/ui` + `pkg/ui/app` + `pkg/ui/kit` (Metal on macOS, Vulkan/wgpu on Linux) |
| `packages/mcp/` | `gaffer.mcp` | `[Env, Fs, Net, Stdio, Clock, Process]` | Stdio MCP server (`gaffer-mcp`) built with `pkg/mcp` + `pkg/mcp/stdio` (22 strict-schema tools, 3 resources, prompts) |
| `packages/sim/` | `gaffer.sim` | `[Net, Fs, Env, Stdio, Clock, Random, Scheduler]` + `ffi` | Cross-platform 5-accessory Elgato HTTP + mDNS simulator (`gaffer-sim`) with fault/offline/battery/external-change injection |
| `packages/tools/` | `gaffer.tools` | `[Env, Fs, Net, Stdio, Clock, Process, Random, Scheduler]` + `ffi` | Development only: offline driver generator and simulator integration checks using `pkg/pty` |
| `data/` | — | — | macOS LaunchAgent (`io.mineiro.gaffer.plist.in`), `Info.plist.in`, Linux systemd + D-Bus activation templates, `.desktop`, D-Bus XML contracts (`data/dbus/`) |
| `assets/icon/` | — | — | Procedural Blender 5.3 scene (`gaffer_icon.blend`, `build_icon.js`), RunPod GPU-rendered `Gaffer.icns`, master PNGs, and Linux hicolor icon pack |
| `assets/fixtures/` | — | — | Original fixture geometry and reference renders. Edit `build.js` and regenerate `packages/gui/model_*.blood` as described in `assets/fixtures/README.md`. |

`gaffer.core` performs **no I/O** (`caps: []`) and must stay that way.

## Architecture & Invariants

### Desired vs Reported vs Sent/Flight
- `desired` — what gaffer is trying to make true. Clients read this for instant responsiveness.
- `feedback` — `.Offline`, `.Unconfirmed` (reachable without state readback), or `.Reported { state }`. Only the last supplies `LightView.reported`. Use `online` for reachability.
- `packages/daemon/driver.blood` registers native drivers at compile time. A `DriverDevice` binds a stable ID to a typed `Endpoint`. The Elgato route stores a parsed IPv4 address; the opt-in simulated panel uses a private Unix socket. Route changes invalidate outstanding replies.
- `--experimental-litra-glow` opts in to one USB Glow (IOKit or hidraw). Its HID transactions are serialized per device. For automated tests use only the private `--sim-litra-glow PATH` transport; never invoke a physical diagnostic or use the regular desk.
- `sent` and `flight` — last write transmitted and timed fade steps still queued (`pushes` sequence counter prevents stale responses from overwriting newer intent; `settings_seq` does the same for `/elgato/lights/settings`).
- **Discovery finds lights; it never removes them.** mDNS record lapses trigger an immediate HTTP probe and coalesced active re-query (`1 s`, then `90 s` while lapsed), never removal.
- **3-strike offline hysteresis** on refresh errors avoids flapping on transient Wi-Fi hiccups; recovery automatically re-runs `GET /elgato/accessory-info`.
- **Push retries** use exponential backoff (`250 ms`, `750 ms`, `2000 ms`) and cancel remaining fade flight steps on hard failure.
- **Single-owner event loop (`std.sys.Poll`)**: the daemon owns `World` on one thread and offloads device I/O to worker tasks via channels + `Poller.waker()`. No lock-across-await deadlocks.
- **Rehearsal**: `PlanScene` leaves devices, configuration and history untouched. Studio and Compare require separate confirmation of final B. `ApplyReview` consumes one daemon-issued ticket; after an uncertain reply use `CheckReview` only. Checking an unused ticket revokes it.
- **Non-destructive config persistence**: `config.toml` saves atomically via `std.sys.Fs.write_atomic`. If an existing config file fails to parse on startup, `healthy = false` prevents routine saves from clobbering the user's file.

### Elgato Device Protocol (Control Center 1.9.2 Parity)
- Discovered via mDNS `_elg._tcp.local.` (keyed on TXT `id=` MAC, early classification via `dt=`, model via `md=`, confirmed via `/elgato/accessory-info` `hardwareBoardType`).
- Supported board types: `53` Key Light, `54` Eve Light Strip, `57`/`70` Light Strip, `200` Key Light Air, `201` Ring Light, `202` Key Light Mini (battery + Studio Mode), `204` Ring Light Air (battery), `205` Key Light MK.2 (remote), `206` Light Strip Pro (HSV + `ledCount`), `210` Key Light Neo (Wi-Fi LED + power-info + remote), `214` Key Light Air MK.2 (Wi-Fi + Fav1/Fav2 LEDs + power-info). Unknown board types degrade gracefully to CCT.
- HTTP on port `9123` (5 s timeout, redirects disabled, 1 MiB body limit):
  - `GET|PUT /elgato/lights` — CCT (`on`, `brightness` 0–100, `temperature` mireds 143–344) or HSV (`on`, `brightness`, `hue` 0–360, `saturation` 0–100).
  - `GET /elgato/accessory-info` — identity, `wifi-info`, `power-info`, `bt-info`, `ledCount`.
  - `GET|PUT /elgato/lights/settings` — power-on behavior (`1` defaults / `2` last used), transition durations, Mini `battery.energySaving` + `battery.bypass`, Neo/Air MK.2 `ledIndicator.{wifi,favourite1,favourite2}`, MK.2/Neo `remoteControl`.
  - `GET /elgato/battery-info` — Mini battery telemetry (`powerSource == 2` means battery, else AC).
  - `POST /elgato/identify` — physically blinks the unit (or `nod` dip when the `nod` option is on).
- Integer mired rounding is load-bearing and pinned by exhaustive tests (`143..=344`):
  ```
  mired  = clamp((1_000_000 + kelvin / 2) / kelvin, 143, 344)
  kelvin = clamp((1_000_000 + mired / 2)  / mired,  2900, 7000)
  ```

### Security Model
- **Trust boundary**: the local Unix socket (`0600` inside user-owned directory) and Linux session bus.
- **mDNS boundary (`packages/daemon/mdns.blood`)**: endpoints store parsed `Ipv4Addr` (never hostnames), HTTP disables redirects, all strings pass through `gaffer.core.text.sanitize`, and IDs pass through `gaffer.core.text.normalize_id` (capped at 128 ASCII alphanumerics).

## Build, Test & Verification Commands

Requires **Blood `0.0.25`** and Clang 16+.

- `blood check` — typecheck and capability-check all workspace packages.
- `blood lint` — run linter across all workspace packages (must stay at 0 findings).
- `blood test` — run the full unit & integration test suite (needs no hardware or LAN).
- `scripts/check` — runs `blood check`, `blood lint`, and `blood test` (`--quick` skips tests).
- `scripts/audit.sh` — runs `gitleaks`, `shellcheck`, `actionlint`, and `zizmor --persona pedantic`.
- `scripts/release.sh VERSION [NAME]` (or `git release VERSION [NAME]`) — first add a matching `## [VERSION]` entry in `CHANGELOG.md`. Checks, packages, commits and tags `vVERSION` with optional single-line title `vVERSION — NAME`. All channels use `.github/workflows/release.yml`. Only stable `X.Y.Z` updates GitHub Latest and the default Homebrew and Nix packages. `X.Y.Z-alpha.N`, `X.Y.Z-beta.N` and `X.Y.Z-rc.N` are GitHub prereleases (N = 1–255, matching Apple’s build suffix range). `scripts/publish.sh` updates Homebrew and Nix preview on every release, including finals. `scripts/test-release.sh` checks the policy offline.
- `make build` — compiles all 6 binaries into `build/release/`.
- `make macos-app` — packages `build/Gaffer.app` with `assets/icon/Gaffer.icns`.
- `blood run gaffer.tools.driver.main -- acme_panel` — create a protocol test from the binary driver example.
- `make test-drivers` — run offline driver generator, capability and protocol tests.
- `./build/release/gaffer-gui --demo-glow` — offline mixed-brand Studio. Test rotation, lighting and cache reuse with `blood test packages/gui/fixture_tests.blood`.
- `make e2e` — runs 24 live end-to-end checks against `gaffer-sim`, a simulated binary panel and a Glow report peer (including mixed drivers, UDP multicast mDNS, HSV strips, Mini Studio Mode, gangs, scenes, Safe Apply, timed transitions, undo, MCP, TUI PTY, and 3-strike offline recovery).
- `make DESTDIR=/tmp/root PREFIX=/usr install` — Linux staged install (`DESTDIR`-safe; `@BINDIR@` always substitutes `$(BINDIR)`).
