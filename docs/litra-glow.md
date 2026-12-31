# Test a Logitech Litra Glow

**Experimental · USB · macOS or Linux.** This driver has passed simulator
tests. We need owners to check a real Glow. The Beam and Beam LX use other
product IDs and are excluded. One read-only result is useful, even if the
test fails. You can stop after step 1.

Download `gaffer-<platform>.tar.gz` and its `.sha256` file from
[0.4.0-rc.1](https://github.com/mineiro/gaffer/releases/tag/v0.4.0-rc.1).
The stable 0.3.0 release lacks this driver. Choose `macos-arm64` (Apple
silicon), `macos-x86_64` (Intel), `linux-x86_64` or `linux-arm64`.
The smaller test kits in the [hardware testing issue](https://github.com/mineiro/gaffer/issues/1)
also work. Unzip the kit first and substitute its `litra-glow-` filename below.

In a terminal in the download folder, check the checksum and extract the
archive into an empty directory. For example:

```sh
shasum -a 256 -c gaffer-macos-arm64.tar.gz.sha256
mkdir glow-test
tar -xzf gaffer-macos-arm64.tar.gz -C glow-test
cd glow-test
```

Substitute your filename. Continue only if the checksum says `OK`.
Apple signing and notarization cover the Mac app and disk image only.
If your OS blocks them, stop and tell us. Keep system protections enabled.
The test itself runs locally without installation, a vendor account or a vendor app.

## 1. Read the light

Connect **one** Glow via USB. Close other lighting apps. In the extracted
folder containing `bin`, run:

```sh
./bin/gafferd --diagnose-litra-glow
```

This sends three queries, prints one line and exits. It doesn't set power,
brightness or temperature, start the daemon, or read your Gaffer configuration.
Example output:

```text
Gaffer 0.4.0-rc.1 | macos | Litra Glow (experimental, USB) | on=true brightness=50% temperature=4000K
```

Try a brightness button on the lamp and run the command again. Does the
number move in the right direction? Did querying it change the lamp?
Record your initial settings so you can restore them.

If detection fails, check the USB data cable, try a direct port and disconnect
other Glows. On Linux you need read/write access to the Glow's `hidraw`
interface, even for queries. Never run Gaffer as root. On systems using
systemd-logind, an administrator can grant the active local user access to
this product with `/etc/udev/rules.d/70-gaffer-glow.rules`:

```text
SUBSYSTEM=="hidraw", KERNEL=="hidraw*", ATTRS{idVendor}=="046d", ATTRS{idProduct}=="c900", TAG+="uaccess"
```

Reload the rules and reconnect the Glow. To revoke access, remove that rule,
reload the rules and reconnect. If you prefer, report the permission error
and stop here.

## 2. Optional: try the controls

**These commands change your lamp.** Point it away from your eyes. Start in
a fresh terminal in the extracted folder. This creates a temporary desk
with its own configuration and socket, disables network discovery and D-Bus,
and prevents automatic daemon startup. Keep this terminal open.

```sh
desk=$(mktemp -d /tmp/gaffer-glow.XXXXXXXX)
export GAFFER_SOCKET="${desk:?}/desk" GAFFER_CONFIG="$desk/config.toml"
export GAFFER_NO_DBUS=1 GAFFER_NO_MDNS=1 GAFFERD_BIN=/bin/false
./bin/gafferd --experimental-litra-glow --no-mdns &
```

Run `./bin/gaffer list`. Continue only if **Litra Glow is the only light**
and it is online. Run one line at a time and watch the fixture:

```sh
./bin/gaffer on glow 25% 4000k
./bin/gaffer set glow 50%
./bin/gaffer set glow 3200k
./bin/gaffer set glow 5600k
./bin/gaffer off glow
```

- Does the lamp turn on, get brighter, get warmer, get cooler, then turn off?
  Check the physical lamp; `list` displays requested levels immediately.
- Use a button on the light. Run `./bin/gaffer refresh glow`, wait a couple
  of seconds and run `./bin/gaffer list`. Did it pick up your change?
- With no edits pending, unplug the Glow. Allow about 45 seconds for three
  failed refreshes, then check `list`. Reconnect **the same lamp**. Within
  about 15 seconds, does it come back once with the correct settings?

The desk maps 0–100% to 20–250 lumens while on. Use `off` for darkness.
The desk sets 2900–6500 K in 100 K steps. The diagnostic can read 2700 K
or 2800 K selected on the lamp. A subsequent edit can raise that to 2900 K.
The driver checks the USB serial when available. Two serial-less units
cannot be distinguished; never swap lamps during a test.

Stop the test daemon in the same terminal:

```sh
./bin/gaffer daemon stop
```

If the CLI cannot reach it, bring the background job forward with `fg` and
press Ctrl+C. Close the terminal to clear the temporary environment. Stopping
leaves the lamp at its last setting. Restore your original settings using
the lamp's buttons. You can delete the temporary desk and test folder.

## 3. Report what happened

Reply on the testing issue, or [file a hardware test result](https://github.com/mineiro/gaffer/issues/new?template=hardware-test.yml).
Include the build's run link or checksum, OS and CPU, the diagnostic line
before and after a button press, and which checks passed, failed or were
skipped. For a failure, tell us what you did, what you expected, and what
the lamp actually did. Include firmware only if you already know it.

The diagnostic omits serials, device IDs, paths, USB dumps and network details.
Review it before sharing. Please leave out screenshots of your desktop,
full logs, configuration files and other identifying details.
