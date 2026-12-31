# Studio fixtures

| Elgato Key Light MK.2 | Logitech Litra Glow |
| :---: | :---: |
| ![Wide panel with a black bezel and ball mount](key.png) | ![Square light with a frosted edge and monitor clip](glow.png) |

These are Blender reference renders. [The running desk](studio.png) draws the
same parts in Blood, with an independent light level and color for each lamp.
The pictures show the requested output. Only a device report can confirm what
the lamp did.

## Try the models

From the repository root, with the [build prerequisites](../../README.md#build--test-from-source):

```sh
blood pkg fetch
mkdir -p build/fixtures/screens
blood build --release gaffer.gui.main -o build/fixtures/gaffer-gui
build/fixtures/gaffer-gui --snapshot-dir build/fixtures/screens
build/fixtures/gaffer-gui --demo-glow
```

Both modes use a local demo desk. Click the first or second fixture in the
Mixer. Drag sideways to see the rear controls, use the arrows to turn 30°,
or click the model to return to the starting angle. Rotation changes only the
view. Try a warm preset, lower Master, solo the other lamp, then use Blackout
and Restore. The housing should remain visible throughout. At 0% on the
Glow fader, look for **20 lm · minimum** in the Inspector. Blackout should
take the target to **0 lm** without changing the fader.

![Inspector views: warm MK.2 and cool Glow above their rear controls and mounts](inspector.png)

These crops come from `fixtures_key.png`, `fixtures_glow.png`,
`fixtures_key_back.png` and `fixtures_back.png` in the snapshot directory.
Compare `fixtures_minimum.png` with `fixtures_blackout.png` to check the
diffuser at minimum power and with all output muted.

In [Devices](devices.png), the Mini is online and switched off. Compare
`fixtures_devices.png` and `devices_dark.png` with `devices_status.png`:
the latter simulates a Glow awaiting confirmation and an unreachable Neo.
`devices_compact.png` opens the Inspector at minimum window size.
`devices_offline.png` shows the Neo’s last known details. In `devices_retry.png`,
the MK.2’s target is **On**, its last report was **Off**, and the Mini has
low battery and weak Wi-Fi. `devices_cached.png` shows the read-only list
after losing the daemon connection.

## Rehearsal

Press **V** in the mixed demo to compare the warm mix with **Product Shot**.
Select **Light Strip Pro**, raise its hue once to 227°, then press **4**.
The [draft screenshot](rehearsal.png) shows B at 40% of the fade. The fixture
thumbnails still show A, and **Final output A → B** shows the end levels.
Press **0** to match the two pictures, **=** to see the end, or **Esc** to
discard the draft.

The snapshot command above writes `rehearsal.png`, `rehearsal_draft.png`
and `rehearsal_small.png`. The linked screenshot is `rehearsal_draft.png`
scaled to 1475 pixels wide. The small view uses the regular demo’s linked
pair at 640×480.

`rehearsal_ready.png`, `rehearsal_confirm.png` and `rehearsal_mini.png`
simulate the final comparison and confirmation using the same demo fixtures.
Check that **Apply B…** and **Apply live** appear in different places and
that Mini Desk only offers cancellation or closing. Snapshot mode never
connects to a daemon.

## Where the shapes come from

[build.js](build.js) defines original geometry from published dimensions and
product views. Use the [Elgato](https://www.elgato.com/ww/en/p/key-light)
and [Logitech](https://www.logitech.com/en-us/shop/p/litra-glow) pages as
visual references. The MK.2 body follows the published 350 × 250 × 35 mm
envelope. The Glow proportions are estimates. The monitor clip and stand are
shortened so they remain readable above a fader. Each fixture is framed
individually, so the images do not show relative physical size. Adjust
`thumbnail_model` in [fixtures.blood](../../packages/gui/fixtures.blood)
to change the small views without affecting the rotating Inspector.

The same `part` calls build the Blender meshes and emit
[model_key.blood](../../packages/gui/model_key.blood) and
[model_glow.blood](../../packages/gui/model_glow.blood). Edit the script
and regenerate the exports together. Only the exported Blood definitions
are needed to build the GUI. The `.blend` scenes are local working files.

## Regenerate a model

Use Baku (`ba`, tested with 0.7.5) and Blender 5.3 from the repository root.
Choose a fresh session name: `session.reset` empties that session. This example
replaces the Glow export. For the MK.2 use `key` in place of `glow`.

```sh
ba --session gaffer-glow session.reset
ba --session gaffer-glow script assets/fixtures/build.js --root "$PWD" \
  --params '{"model":"glow","export":true}'
ba --session gaffer-glow session.save --path "$PWD/assets/fixtures/glow.blend"
ba --session gaffer-glow render.frame --preset workbench --path "$PWD/assets/fixtures/glow-check.png"
ba --session gaffer-glow render.frame --path "$PWD/assets/fixtures/glow.png"
ba --session gaffer-glow session.shutdown
```

Review the workbench view before rendering the final PNG. Keep temporary
views and downloaded reference photos out of the change. To experiment
without writing Blood files, omit `"export":true`.

## Add a shape

1. Record the product revision, source of the dimensions and any estimates.
   Start with the silhouette, bezel and mounting hardware. Add controls,
   sockets and surface details that help identify the back. Use original
   geometry and materials you can share.
2. Add a model choice and its parts to `build.js`. Units are millimeters,
   Z is up, and the front faces −Y. `part` takes a label, finish, center
   `[x,y,z]`, size `[width,depth,height]`, XZ corner radius, depth bevel,
   and optional pitch and yaw in degrees. Only `Diffuser` and `Frost` emit
   light. Frame the model with `center` (vertical offset) and `span`
   (orthographic width) at 5:4. Leave space for the corners throughout a turn.
3. Export and connect the new shape in
   [fixtures.blood](../../packages/gui/fixtures.blood). Select by board kind
   or driver-owned profile identity. A user can rename any light. Keep
   fallbacks for unknown panels and strips.
4. Add a test in [fixture_tests.blood](../../packages/gui/fixture_tests.blood)
   and run `blood test packages/gui`. Check `fixtures_*.png` in both themes,
   plus `studio_small.png` and `studio_inspector_small.png`. Look for clipped
   halos, light leaking through opaque backs, and controls that overlap at
   small sizes. Check the actual Mixer thumbnail as well as the larger model.

The [renderer](../../packages/gui/fixture_render.blood) uses a depth buffer
and four samples per pixel. It caches the shaded housing, visible diffuser
and soft halo at 160 × 128 for each thumbnail shape and 360 × 288 for the
current Inspector view. Changing the brightness or color recomposites these
layers. Turning the model rebuilds only the Inspector view.
