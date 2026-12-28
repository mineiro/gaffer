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

`gafferd` owns discovery, hardware I/O, gangs, scenes, and dimmer physics once over a fast Unix-domain socket (plus a pure-Blood Linux D-Bus session bridge). Every UI is a thin client.

## Supported Platforms & Accessories

- **Operating Systems:** **macOS 15+ (Apple Silicon & Intel Universal)** (LaunchAgent + native Metal `Gaffer.app` + Pop-Out Mini Desk + Menu Bar Extra + SketchyBar watch) and **Linux** (systemd user unit + D-Bus activation + Waybar watch + Vulkan/wgpu GUI).
- **Elgato Accessories** (capability table derived from Elgato Control Center 1.9.2 board types, with graceful CCT fallback for unknown future hardware):
  - Key Light (`53`), Key Light Air (`200`), Key Light MK.2 (`205`), Key Light Air MK.2 (`214`), Key Light Neo (`210`)
  - Key Light Mini (`202`) & Ring Light Air (`204`) — live `/elgato/battery-info`, Studio Mode (`bypass`), Energy Saving thresholds
  - Ring Light (`201`)
  - Light Strip (`57`/`70`), Light Strip Pro (`206`), Eve Light Strip (`54`) — full CCT **and** HSV/RGB color control (`#rrggbb`, `hue:`, `sat:`)

## Workspace & Binaries

| Binary | Package | Role |
|--------|---------|------|
| `gafferd` | `packages/daemon` | Single-owner `Poll` daemon: RFC 6762 mDNS, HTTP/1.1 Elgato client, 3-strike liveness, push retry/backoff, atomic non-clobbering TOML config, Unix IPC + Linux D-Bus |
| `gaffer` | `packages/cli` | Scriptable CLI (`list`, `set`, `on`/`off`/`toggle`, `info`, `settings`, `link`, `unlink`, `scene`, `back`, `option`, `device`, `watch`, `daemon`, `completions`) |
| `gaffer-tui` | `packages/tui` | Full-screen interactive terminal studio desk (`pkg/tui`) with color-tinted bars, inspector, scenes/gangs/Hand modals |
| `gaffer-gui` | `packages/gui` | Native GPU app (`pkg/ui` + `pkg/ui/app` + `pkg/ui/kit`) — Metal on macOS, Vulkan/wgpu on Linux |
| `gaffer-mcp` | `packages/mcp` | Stdio MCP server (`pkg/mcp` + `pkg/mcp/stdio`) with 22 strict-schema tools, 3 resources (`gaffer://desk`, `gaffer://scenes`, `gaffer://options`), and prompts |
| `gaffer-sim` | `packages/sim` | Cross-platform 5-accessory Elgato HTTP + mDNS simulator with fault/offline/battery injection for hardware-free testing |

Pure libraries: `gaffer.core` (`packages/core`, `caps: []`, zero external deps) and `gaffer.ipc` (`packages/ipc`, shared NDJSON Unix-socket protocol & client).

## Install

### Homebrew (macOS & Linux)

```sh
brew install mineiro/tap/gaffer            # CLI, daemon (with brew services), TUI, MCP, simulator
brew install --cask mineiro/tap/gaffer-app # Signed, notarized universal Gaffer.app (macOS 15+)
```

### Nix

```sh
nix profile install github:mineiro/gaffer              # CLI, daemon, TUI, MCP, simulator
nix profile install github:mineiro/gaffer#gaffer-app   # Gaffer.app (macOS)
```

NixOS users can also import `nixosModules.gaffer` for on-demand D-Bus + systemd user service activation.

### Linux Desktop App (Prebuilt)

Download `gaffer-app-linux-x86_64.tar.gz` or `gaffer-app-linux-arm64.tar.gz` from [Releases](https://github.com/mineiro/gaffer/releases) (statically linked with `wgpu-native`, with `.desktop` entry and hicolor icons) and unpack into `~/.local` or `/usr/local`:

```sh
tar -xzf gaffer-app-linux-x86_64.tar.gz -C ~/.local
```

### Build & Test From Source

Requires **Blood `0.0.25`** and **Clang 16+** (on macOS, Xcode Command Line Tools).

```sh
scripts/check                              # fetch, typecheck, lint & 420 unit/integration tests
scripts/audit.sh                           # gitleaks, shellcheck, actionlint & zizmor
make build                                 # builds all 6 binaries into build/release/
make e2e                                   # runs 15 live simulator E2E checks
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

## Quick Reference

```sh
# Control lights (CCT, brightness, power, or HSV/hex color on Light Strips)
gaffer on left 65% 4400k
gaffer set all -10%
gaffer on strip #ff6600 80%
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
