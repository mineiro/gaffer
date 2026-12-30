# Contributing device support

You can help with a light you own, a protocol you know, or a test you can run.
Gaffer currently ships an Elgato driver. We welcome other brands, including
early work on devices the maintainers don't have.

## Have a light?

[Search for its model](https://github.com/mineiro/gaffer/issues?q=is%3Aissue)
or [open a device request](https://github.com/mineiro/gaffer/issues/new?template=device.yml).
Tell us the model and how you control it. You can volunteer to test without
writing code or installing a development build.

One particularly useful observation: if you change brightness **on the lamp**,
does the app notice? That helps distinguish a device report from a display of
the last command. If you have permission to share an example, a few lines
like these are enough:

```text
Elgato Key Light, local HTTP, illustrative example
Action: turn on at 75%, 4000 K
PUT /elgato/lights  {"numberOfLights":1,"lights":[{"on":1,"brightness":75,"temperature":250}]}
Observed: brightness 75, temperature 250 mired (4000 K)
```

Remove IP and MAC addresses, serial numbers, network names, tokens and pairing
data. Keep raw traffic dumps, configuration files and full logs out of public
issues and pull requests. Report vulnerabilities [privately](SECURITY.md).

## Help model a fixture

You can help us get a light’s shape right without writing code or installing
Gaffer. In a device issue, include its exact model and a description of the
mount, diffuser and controls. A ruler measurement or your own front, side and
rear photos help us distinguish similar revisions. Cover serial numbers,
barcodes and QR codes, check reflections and remove location metadata before
uploading. A link to the manufacturer’s product page also helps.

For an example, see the [Key Light MK.2 and Litra Glow models](assets/fixtures/README.md).
The guide covers the Blender source, Blood export and hardware-free visual
checks. Artwork and hardware verification can be contributed separately.

## Driver maturity

| Stage | Evidence | Current examples |
| --- | --- | --- |
| Experimental | Implemented protocol, offline fixtures and a simulator test through the daemon. Requires explicit opt-in. | [Litra Glow over USB](docs/litra-glow.md) |
| Community verified | An owner has confirmed the controls on physical hardware. Link the report, platform, build, model and remaining gaps. | Awaiting reports |
| Supported | Hardware validation and regression coverage for the advertised behavior, reviewed by maintainers. | Elgato HTTP |

Keep the status specific to the model, transport and tested controls. A
successful diagnostic alone verifies only reading. Include independent
observations of power, brightness, white temperature, physical button changes
and reconnects before proposing promotion for the Glow. Record discrepancies
as sanitized regression fixtures. The fictional panel is a development aid.

**Organizing a Glow test:** run the manual **Litra Glow test builds** workflow
on `main` after reviewing the commit. Link its run and the [owner checklist](docs/litra-glow.md)
in a device issue titled “Logitech Litra Glow: looking for USB testers on macOS
and Linux”. Ask owners to reply there or use the [result form](https://github.com/mineiro/gaffer/issues/new?template=hardware-test.yml).
Artifacts expire after 14 days. To build locally, run `scripts/package.sh macos-arm64 --litra-glow`
or substitute a supported target. These unsigned kits contain only the CLI,
daemon, instructions and licenses. No release tag is needed.

## Write an adapter

**A new model that already speaks Elgato HTTP?** Start with the board ID,
`capabilities_for_board` in [accessory.blood](packages/core/accessory.blood)
and a matching [profile test](packages/core/accessory_tests.blood). Check the
long and short labels if you add a kind. Keep the fallback for unknown boards.

**A different protocol?** Start with a single test file. It can show how to
encode a setting, decode a reply, or both. The example runs against the daemon's
in-memory desk without discovery, a socket, or a real light.

From a checkout with [Blood and Clang](README.md#build--test-from-source),
run these commands in the repository root. If you need
Blood, `scripts/install-blood.sh build/blood` installs the pinned compiler
on Apple silicon and Linux (x86-64 or ARM64). Add it to your shell with
`export PATH="$PWD/build/blood:$PATH"`.

```sh
blood pkg fetch
blood run gaffer.tools.driver.main -- acme_panel
blood test packages/daemon/acme_panel_driver_tests.blood
```

Use a short lowercase name for your protocol in place of `acme_panel`.
The [Blood generator](packages/tools/new_driver.blood) creates
`packages/daemon/acme_panel_driver_tests.blood` and
refuses to overwrite it. Start with the passing example, then replace the
fictional bytes with samples from the device or published specifications.
Record the model, firmware if known, and source of the samples in a comment.
An expected message should come from an independent example, so a bug in the
encoder can't also generate the expected answer.

- **Writes:** `check_driver_writes` passes the encoder the actual targets from
  `World.take_due`. Supply the normal, Master at 50%, and Blackout commands for
  one lit fixture. The test also checks Restore and reset. With a 75% fader,
  Master at 50% sends 38%; Blackout switches power off; Restore returns to 38%;
  reset returns to 75%. Leave fades, scaling, retries and history to `gafferd`.
- **Reports:** `check_driver_report` checks a good reply against [`PartialState`](packages/daemon/driver.blood)
  and expects a malformed reply to fail. Keep absent fields `.None`. Both
  `.Some(false)` and `.Some(0)` carry information. Add cases for device-specific
  ranges, rounding, unsupported modes and truncated messages.
- **Write-only devices:** submit just the write test and explain what the
  device acknowledges. Sending a packet does not confirm the light changed.
  Use the [simulated panel tests](packages/daemon/panel_driver_tests.blood)
  to see how the daemon handles a successful write without state feedback.

See the [binary example](packages/daemon/example_driver_tests.blood) and
[real Elgato white and color tests](packages/daemon/driver_tests.blood).
Use `Vec<u8>` for binary messages or `str` for text. Run `make test-drivers`
to check all the driver examples, generator tests and accessory profiles.

## Send a pull request

Small, independently testable changes are welcome. Link the device issue,
list the controls you verified and any gaps, and say which evidence came from
hardware, a simulator or documentation. Include the commands you ran. Run
`scripts/check` before submitting.
CI runs the Blood tests on macOS and Linux. An untouched example doesn't
establish device support.

### Connecting a tested protocol

Drivers are reviewed Blood source compiled into `gafferd`. A test file alone
never registers a light. Discuss permissions, discovery and how to probe a
device safely before adding live I/O. Prefer local control.

1. **Describe one device.** Add a variant to `Endpoint` in
   [driver.blood](packages/daemon/driver.blood) and handle it in `same_driver`,
   `address`, `profile` and `execute`. Give it only the routing data it needs.
   `address` goes to clients. Keep private paths and credentials out of it.
2. **Announce it.** Return a `DriverDevice` with a stable, driver-prefixed
   uppercase alphanumeric ID, a name, model and endpoint. Keep the ID stable
   when an address changes. Hand discoveries to `on_found_light` in
   [supervisor.blood](packages/daemon/supervisor.blood). For startup-only
   registration see `--sim-panel`. Elgato keeps its existing IDs and
   [mDNS discovery](packages/daemon/mdns.blood). Each endpoint identifies one
   light at a time. For a bridge, include the individual lamp's channel or
   address in the endpoint.
3. **Declare the controls.** Set `DriverProfile` capabilities, temperature
   limits and step size. Leave optional operations disabled until implemented.
   [World](packages/daemon/world.blood) applies limits after fades and
   tungsten warming as well as during edits. Keep `gaffer.core` free of I/O.
4. **Implement `Refresh` and `Write`.** Workers receive `DriverRequest` and
   return `Result<DriverResponse, str>`. Bound response size and wait time.
   Return `.Report { partial }` for a device reading, `.Unconfirmed` for a
   successful presence probe or transmission without readback, and `.Err`
   for a failure. The daemon owns retries, liveness, scenes and history.
   Set `serial_io` for a shared request/reply stream that cannot overlap
   reads and writes. The supervisor queues a fresh read after the last write.
   [Elgato](packages/daemon/elgato.blood) also implements info, settings,
   battery and identification.
5. **Test both sides.** Exercise the worker replies offline, then check the
   actual messages with a simulator. The [fictional panel](packages/daemon/panel.blood)
   takes `--sim-panel A=/absolute/socket` on `gafferd`. Its
   [test peer](packages/tools/panel.blood) receives one four-byte frame per
   connection: four zeroes for a probe, or `0x10`, power, brightness and
   hundreds of Kelvin (32–56). `make e2e` creates the socket, runs this peer
    alongside an Elgato simulator, and checks both outputs on the same desk.

The [Glow driver](packages/daemon/litra.blood) uses public
[HID++ command examples](https://github.com/timrogers/litra-rs/blob/e05d931987dde49d6ce8b756faa22ac8e997bf9d/src/lib.rs).
Its [independent simulator](packages/tools/litra.blood) uses `--sim-litra-glow PATH`
and the same 20-byte reports as USB. No simulator failure falls back to hardware.

IPC v2 exposes reachability as `online`. A reachable light can have no
`reported` value. Its fader still shows the requested mix, and it participates
in online scenes. The group has a confirmed level only when every online
member has supplied a report.

Use synthetic fixtures or an isolated simulator in automated tests. For
Elgato integration, `make e2e` runs the [Blood simulator tests](packages/tools/e2e.blood)
with private sockets, temporary configuration files and D-Bus disabled.
Control tests use loopback with discovery disabled.
The final discovery check uses multicast on UDP port 25353. Stick to
`make test-drivers` for offline testing.
