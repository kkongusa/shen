# Ocean ripple prototype

**Status:** retained historical experiment, not part of the production test suite.
Its scene and test still assume the former fixed-patch simulation API, while the
shared application simulation now uses connected tiles. The relocated launcher
builds and starts Godot, but the experiment currently reports a missing `origin`
property and its outside-patch rejection assertion fails. These incompatibilities
predate the folder relocation. Use the main application's ripple controls and
`make test` from the repository root for the supported implementation.

This separate experiment combines Shen's FFT ocean with the independently
implemented GPU height-field ripple simulation now shared with the main
application. It does not use code from the unlicensed ripple demo.

From the Shen repository root, run:

```sh
sh 1.0/sandbox/ripples/run.sh
```

The launcher builds the normal Shen runtime, stages this experiment under
`1.0/build/waves1/ripple_prototype`, and opens it. It has the same Godot 4.3,
Vulkan and build requirements as the main application.

Click **Drop object**; the orange ball falls and creates ripples when its
center reaches the mean sea level. **Drop automatically** repeats the test.
Adjust impact strength, radius and normal strength; **Clear ripples** empties
the field, and **Pause** freezes the simulation and ball. Right-drag to look;
WASD moves, Q/E moves vertically, Shift speeds up, and the wheel changes speed.

The fixed patch covers 32 x 32 metres around the world origin. It stays in place
as the camera moves. Waves are deliberately subdued to make the experiment easy
to see. The simulation changes ocean height and shading; geometry detail varies
with the ocean mesh. This is a feasibility prototype: collisions use the mean
water level rather than the animated wave height, and there is no splash,
buoyancy, island interaction, recording, or offline take replay. The simulation
uses fixed steps but may slow under sustained low frame rates.

To run the focused Vulkan integration test:

```sh
sh 1.0/sandbox/ripples/run.sh --test
```
