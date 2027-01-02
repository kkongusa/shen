# Music Ocean prototype

An application built around the vendored [GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) project.
Choose between MIDI-driven animation with matching audio and audio-reactive animation
driven directly by a WAV file. Both change wave displacement and foam while the ocean
simulation continues.

## Setup and run

The source build currently targets Linux x86_64. It needs a graphical Vulkan
session, Godot 4.3, Node.js, `make`, CMake and rsync. With a native Godot install,
it also needs a C++ compiler, Python 3, and FreeType development headers. The
GodotSharp Flatpak provides the compiler, Python and FreeType through its SDK.
From the repository root (the same commands also work from `1.0/`):

```sh
make
make run
```

The first build compiles the native ImGui extension and imports resources, so it
can take several minutes. The generated runtime is in `1.0/build/waves1`
relative to the repository root; it does not
overwrite the source prototype or any recordings or settings there. The build uses
an installed `godot` executable if available, otherwise the GodotSharp Flatpak.
Set `GODOT_BIN` to a different Godot executable when necessary. On a Wayland
desktop, use `GODOT_DISPLAY_DRIVER=wayland make run` to start both the preview
and offline worker with Wayland. Set `JOBS` to change the default of four compiler
jobs.

Select **Audio reactive (WAV only)** and click **Play**, or select MIDI mode to
use the original note-based animation. The 16-second demo is synthesized locally,
with no external music or soundfonts. `make test` runs the integration tests
with the GodotSharp Flatpak; the recording tests require host FFmpeg and ffprobe.
Those tests currently use `flatpak-spawn` and do not support native Godot.

The patched ocean source, its license, and attribution are in
[vendor/GodotOceanWaves](../vendor/GodotOceanWaves). The ImGui extension, Dear ImGui, godot-cpp,
dear_bindings, and PLY sources are vendored at pinned revisions; their provenance
and build changes are documented in [vendor/README.md](../vendor/README.md). The build does not depend
on an adjacent GodotOceanWaves checkout or download dependency source.

## Audio level monitor

The compact **Master** meter below the main playback buttons shows the final
mix in dBFS. **Audio...** opens a non-modal window with live levels and held peaks
for ocean/wind, WAV music, rain ambience, fireworks, bonfire, water splashes and
each instrument with an audio bus. New instruments appear automatically.

Aim for master peaks around -6 to -3 dBFS. Yellow indicates levels above -1 dBFS;
red **CLIPPED** means the mix reached 0 dBFS. The red warning and held peaks
remain until you click the warning or **Reset peaks and clipping warnings**,
including after playback stops or the source window closes. Nothing is muted,
normalized or turned down automatically. Use the existing source volume controls
to adjust the mix.

**Source limited** is a separate red warning: an instrument's buffered input
reached its limiter's soft-clipping or ceiling region before reaching Master.
This can happen with high ensemble master/instrument gains even when Master is
below 0 dBFS. **Audio...** marks the affected instrument **LIMITED** and exposes
its held pre-limiter peak in the value tooltip. Lower that instrument's ensemble
gain (or the ensemble master gain); its ordinary volume fader is after the limiter
and cannot undo distortion already introduced there. The warning remains until
reset, and does not change gain, limiter settings or the sound.

Master detection checks buffered audio samples, including brief peaks between
UI frames; an explicit warning appears if a long UI stall overflows that buffer.
Source meters sample the audio buses after gain, spatial attenuation and effects
(including instrument limiters); they identify loud contributors, but can miss
very short source transients. This is sample-peak monitoring, not inter-sample
true-peak measurement. Instrument limiter detection also uses buffered samples,
with an explicit monitoring-gap warning on overflow. It cannot identify distortion
already baked into recordings or clipping in external audio hardware. The monitor
is not included in exported movies.

## Ocean configuration

Open **Ocean...** in the main panel, or press **Ctrl+H**, for native Shen
controls with the same styling and **Save as default** behavior as other menus.

Live control menus (Ocean, Clouds, Instruments, Ripples, Flight, Island details
and the asset gallery) are non-modal: leave several open and operate them
independently. Drag their title bars to arrange them; reopening a menu retains
its position for this session, and opening an already-visible menu focuses it.
New windows are staggered so one does not completely cover another. Keyboard
camera movement is suspended while a tool window or text field has focus;
click the scene to resume navigation. Performance also offers an opt-in camera
navigation mode for moving while that panel has focus. General settings, recording destination
confirmations and file pickers remain modal.

- **Waves:** separate pages for each cascade (overlapping wave layer), with
  tile dimensions, displacement/normal scales, wind speed/direction, fetch,
  swell, directional spread, high-frequency detail, whitecaps and base foam.
  Tooltips explain the controls. Displacement and foam are the **unmodulated
  baselines**, even while music is playing.
- **Quality:** FFT/map resolution (128, 256, 512 or 1024), low/high mesh quality,
  wave updates per second (0 means uncapped), and sea spray.
- **Water:** enable underwater visibility, adjust **Water clarity** (0.5–100 m,
  default 12 m) and **Wave refraction** (0–24 pixels, default 8).
  Shallow instruments remain visible; underwater distance progressively removes
  red light and fades objects into the water color. Clarity is the light-path
  distance retaining 10% green light, not a sharp vertical-depth cutoff.
  Foam still obscures objects, and grazing angles reflect more of the surface.
  Reduce **Foam amount** in the Waves tabs for a clearer view; zero refraction
  disables distortion without hiding submerged instruments.
- **Apply:** validate and apply only ocean settings. Changes do not stop MIDI
  clouds or music, move the camera, reset instruments or change lighting.
  Resolution changes rebuild GPU wave maps only on Apply, not while editing.
  Applying unchanged settings does not rebuild the generator.
- **Save as default:** atomically save the **staged** ocean settings for the
  next launch, without applying them or saving unrelated playback settings.
- **Restore standard defaults:** stage the original ocean configuration.
  Choose Apply to use it now and/or Save as default to retain it.
  Closing and reopening the dialog reloads the applied values; saved defaults
  remain on disk.

Stop real-time recording, take capture and offline rendering before applying
or saving ocean changes. You can inspect and stage settings while those jobs
run. Water/foam colors remain in the existing main-panel mood controls; use
the mood **Save as default** button for colors and lighting.

Ocean defaults override a startup scene's ocean settings. Old main-menu ocean
snapshots remain a fallback, but explicit ocean defaults take precedence.
New main-header saves capture the full applied scene, replacing older per-menu
overrides. Save Ocean defaults afterward to override just its settings.
Resaving an old main snapshot retains its currently applied ocean in the full
scene. Scene JSON and offline
takes continue to include the full applied ocean configuration, not pending
edits; offline workers ignore personal defaults.

Underwater visibility uses depth-aware screen-space transmission: one opaque
color-buffer copy and a few depth/color reads in the existing water pass, with
no second camera, scene render, ray marching or caustics simulation. Refraction
follows wave/ripple normals and rejects foreground, screen-edge and depth
discontinuity samples to avoid leaking above-water objects into the surface.
Opaque instruments and terrain are supported; transparent objects and geometry
outside the camera view are not available in the screen buffer. This is an
above-water viewing model, not underwater-camera fog or full physical refraction.
Volumetric clouds are clipped at mean sea level so submerged cloud volumes do
not paint over the surface after water switches to the transmitting render pass.
These controls follow ocean Apply/Save as default behavior and are included in
scene exports and offline takes. Older files without them use the new standard
visibility settings; disable visibility to restore the opaque-water appearance.

The old ImGui panel has been removed; the native controls use the same ocean
simulation backend. Open **Flight settings...** to adjust the camera field of
view and see camera position and FPS. Field-of-view changes apply immediately;
use the main header's **Save as default** to retain the camera view.
The ImGui runtime remains loaded for now: removing it caused a reproducible
Vulkan device loss in the saved-menu defaults integration test on Intel graphics.

## Own music

### General settings and personal defaults

Use the **gear / Settings** button in the main panel header. These preferences
are saved per operating-system user in Godot's `user://preferences.cfg`, separate
from exported scene JSON and from the repository. They survive rebuilds and
application restarts.

- **Files:** starting folders for both MIDI selectors, WAV files, recordings,
  takes and exports; a default scene JSON preselected by **Import settings**.
  Each cloud's MIDI selection is saved with that cloud, not here.
  Leave paths blank to use the generated project's standard picker location.
- **Startup import:** optionally import that scene JSON when Shen starts.
  This is **off by default**; choosing a file or saving preferences does not
  import it into the current session. Offline take JSON is not a scene JSON.
- **Defaults:** UI scale, ocean/wind, WAV, and **Hail water splash volume**.
  The splash volume applies globally and immediately, independently of rain
  ambience; 0 mutes it, 1 is the maximum, and 0.7 is the default. The
  **Performance...** panel's Water control adjusts the same volume.
  The maximum is twice the former signal amplitude (+6 dB); 0.5 approximates
  the former maximum before limiting. Existing saved values therefore sound louder.
  Changes remain when the dialog closes; **Save as default** persists them. The volume
  is locked during recording, capture, export and replay and saved in scene
  snapshots and takes for fixed-step rendering. Instrument instances and their
  individual properties are saved with the main scene snapshot or independently
  from **Instruments...**.
- **Recording:** real-time/offline mode and offline export resolution/frame
  rate. These do not change the live recorder's viewport-based capture quality.
- **Pause:** choose whether **Pause** also pauses WAV and ambient/fire audio,
  active recordings and take capture, and offline exports. All three are on by
  default. Changes take effect on the next pause.
- **MIDI:** custom-boundary quiet-tail threshold (**-60 dBFS** by default,
  adjustable from -90 to -20) and hold (**0.15 s** by default, adjustable from
  0.05 to 2 s). Enable **Wait for full sample ring-out** to preserve complete
  sample playback instead; the unused threshold/hold controls become read-only.
  These settings apply to all clouds, but each cloud's signal is evaluated
  independently. Stop MIDI before saving changes.
  **Instruments... > Override quiet-tail settings for this instance** enables
  independent threshold/hold values for a mallet or drum instance. Unchecked
  instances inherit the gear settings; global full sample ring-out still wins.
  Overrides are stored in scene JSON, instrument defaults and recorded takes.
- **Cloud rain:** enable decorative rain for clouds playing MIDI hail (off by
  default) and set its intensity from light to heavy. Rain continues through
  musical rests but stops when a cloud is paused or stopped. Saving applies it
  immediately and makes it the startup default. Rain increases GPU work.
- **Stars:** choose the NASA texture or individually twinkling bright stars,
  observer location, UTC date/time, brightness and optional sky rotation. Stars
  are off by default and appear in a dark weather sky.
- **Hail:** change the color, **Glow brightness** (0-16 in 0.01 steps), and
  **Visual size multiplier** (0.25-10 in 0.05 steps) of all musical hail.
  Try brightness 1-2 and size 2-3 for nighttime visibility. Brightness 0 uses
  natural lighting; the defaults retain the original pale-blue, unlit hail at
  size 1. Changes apply immediately to falling and pooled hail and remain when
  closed. Size changes only the visible spheres, not physical collision radius,
  MIDI timing, impact strength or splash sounds. Save as default persists the
  appearance; scene JSON and takes also store it. Controls lock during recording,
  capture, export and replay. Older scenes keep the current preference; older
  takes without these settings replay with the original hail appearance.
  **Show MIDI note-length comet tails** is off by default. When enabled, MIDI
  hail trails a tapered visual tail at 2 metres per second of key-held duration
  (excluding sustain-pedal extension). At physical impact the tail stays at the
  contact point and retracts over that duration. Notes without a positive
  key-held duration have no tail. Tails do not change collisions, piano key
  behavior or sound, and are included in performance takes and offline replay.
  Enabling tails affects newly launched hail; disabling them clears existing tails.

**Save as default** validates paths, saves atomically and updates the current
controls. Closing discards unsaved edits except live rain, hail appearance and splash-volume
changes. **Restore standard defaults** resets the form;
it also clears saved menu overrides when you save the reset. Scene-specific
overrides disappear on the next launch, without regenerating the current world
just to reset defaults. Stop recording, offline rendering or MIDI hail before
applying general preferences.
Missing folders and failed startup imports are reported in the main status
area rather than preventing the rest of the application from starting.
Offline render workers and automated tests ignore personal preferences so
saved takes and test fixtures remain reproducible.

#### Save the current scene or individual menus

Use **Save as default** in these locations:

- **Main header:** save the current scene as the startup scene with one click:
  camera position, viewing direction, FOV and movement speed; applied island
  terrain, population and materials; weather preset and transition progress;
  sun heading, elevation, size and glow; Moon position, phase, motion progress
  and appearance; bonfire and tiki-torch placement, appearance, lighting and audio; swarm
  choreography, profile and playhead; ocean,
  mood, instruments, clouds, ripples, music selection,
  wave response, audio volumes, flight settings and recording configuration.
  Move to your preferred view, apply your scene changes, then click this button.
  It does not move the camera, regenerate terrain or interrupt the current scene.
  It replaces older menu overrides so they cannot undo the saved composition.
  It captures the **applied scene**, not unapplied Ocean/Island dialog edits.
  No separate scene JSON or startup-import checkbox is needed.
- **Ocean...:** ocean quality and all wave cascades, including staged edits not
  yet applied. These defaults are independent of playback and mood defaults.
- **Beside Sun brightness:** sky, mood, colors and lighting.
- **Island details** or **Island assets & materials:** terrain, population and
  gallery selections, including edited values not yet applied with Generate.
- **Flight settings**, **Ripples**, and **Clouds:** their own configuration.
  Clouds saves all cloud objects, positions, lights and independent MIDI/hail
  settings, including reference, calibrated drop pattern, trajectory mode, score,
  looping, silence, velocity override and placement clearance.
- **Instruments:** the complete instrument collection, including each instance's
  persistent identity, type, name, enabled state, pose, volume, manual drop
  height, mallet sound/labels/note selection or drum dimensions.
  Per-instance quiet-tail overrides are included.
  MIDI and spatial launch maps belong to clouds, independently of receivers.
- **Offline recording options:** recording mode, resolution and frame rate.
- **Bonfire:** the single fire's placement, appearance, lighting and audio.
- **Torches:** all tiki-torch instances, placements, flames, lights and audio.
- **Scenery:** individually edited huts, palms, plants and rocks, their surface,
  scale and height offsets, and deleted generated-object identities.
- **Swarm:** the applied show configuration and playhead. Transport restarts
  held; use Resume or Start explicitly.

Other menus change only their area's saved defaults; saving one after the main
snapshot overrides just that area on the next launch. No save button imports a
scene or interrupts current playback. Saving is blocked during recording, take
capture or offline rendering. Failures are shown rather than replacing saved defaults.
Configuration returns on the next launch; playback, hail already in flight,
automatic camera flight and recording do **not** resume.
Weather and Moon transitions continue from their saved progress, with held
previews remaining held. Saving is a configuration snapshot, not an offline
performance take or a snapshot of individual waves, snowflakes or hail bodies.

Startup order is: standard settings, general preferences, optional scene JSON,
the saved main scene, then any later per-menu overrides. Thus the main scene
restores your saved view even if a different startup JSON is configured.
Manual scene imports later in the session still apply normally. Missing MIDI/WAV
files in the main snapshot produce a warning without losing the saved view or
weather; media paths remain references, not embedded copies. General volume
preferences and saved main-scene volumes remain synchronized.
Existing playback-only main defaults retain their original scope until you
click the main button to save a complete scene.
Use **Settings > Restore standard defaults > Save as default** to clear all
personal defaults, including the saved startup scene.
Use **Instruments > Save as default** to retain the desired startup collection,
and **Clouds > Save as default** to retain cloud-to-instance references.
Manually importing a scene later applies that scene's complete collection.
This refactor uses **scene settings version 3** and **preferences version 2**.
Older files are rejected explicitly; save fresh defaults and scene exports.

For **audio-reactive mode**, select **Audio reactive (WAV only)**, use **Choose WAV**
and press **Play**. No MIDI file is needed. The prototype measures full-spectrum
loudness (RMS) in short windows of the WAV, then smooths the response; it does not
identify individual notes or beats. It accepts uncompressed 8- or 16-bit PCM WAV,
mono or stereo. MP3, compressed WAV, and microphone input are not supported.

For **MIDI mode**, use **Choose MIDI** and **Choose WAV** to select a Standard MIDI
format 0 or 1 file and a supported WAV rendered from the same arrangement. Both must start
at the same musical instant and use matching tempos; there is no automatic offset or
tempo matching. Press **Play** to restart from the beginning. Playback clock drives
the visuals; output latency and frame rate can still introduce timing differences.
The loader supports tempo changes and simultaneous tracks; SMPTE-timed MIDI and format 2
are not supported. Bass notes up to MIDI 60 pulse the water; velocity sets their
strength, percussion channel 10 is ignored, and sound comes from the WAV.

### Cloud figurines

In **Clouds > Appearance**, select a cloud and choose **Buddha conductor** under
**Figurine on cloud**. **None** is the default, preserving existing scenes.
The supplied Meshy model is static and textured; it does not animate or react to MIDI.

**Figurine height** uniformly scales the 2-metre source model (default display
height: 10 metres). **Heading** rotates it around the cloud's local Y axis.
**Seat offset** raises or lowers its base relative to the upper cloud surface;
use a small negative offset if it appears to float over a particular cloud shape.
**Figurine offset (m)** provides X/Y/Z tweaks from the automatic seating position,
in the cloud's local axes. Its Y value adds to **Seat offset**.
**Figurine rotation (degrees)** provides X/Y/Z Euler rotation around the base centre:
X tilts, Y adds to **Heading**, and Z rolls. All tweaks default to zero and update
immediately. The Appearance tab scrolls when necessary to reach these controls.
The figurine follows cloud movement, resizing and rotation. It has no physics
collision shapes and does not intercept hail.

Selections and transforms are retained by scene settings, cloud defaults and
captured takes, including offline/deterministic rendering. Older settings without
figurine fields restore with **None**. Stop the cloud's playback before editing.
Configure the figurine before **Capture take**; later selection/transform edits are
not recorded as take events.
Ensemble cinematic paths include figurines in their clearance checks and frame
the selected conductor/musician figurines as part of the cluster.

See [the asset pack](../../assets/figurines/buddha/meshy-conductor/README.md) for
source, texture and licensing details.

### Shaping the response

**Smoothing** controls how slowly the waves rise and settle in either mode. Start
around 1.5–3 seconds for a mellow response; increase it for longer musical swells.
Zero follows notes or loudness immediately. This is a time constant: after a constant
change, the response covers about 63% of the difference in the selected time.

**Wave strength** controls the maximum extra wave height: 0 disables the musical
effect, 0.8 allows up to 1.8 times the baseline displacement, and the maximum of
20 allows up to 21 times. Strong settings are artistic exaggeration, not a physical
tsunami model.
Foam is capped at 10. Adjust both controls during playback; long smoothing can make
the waves lag behind fast passages. WAV mode reacts to recorded loudness, so a heavily
compressed recording may show less contrast between mellow and loud sections.
Stop or switching modes immediately restores the baseline.

**Ocean and wind** adjusts the two original ambient loops together; **Music / WAV**
adjusts the selected WAV independently. Set either slider to 0% to mute it completely.
Both loops continue when music is stopped. The original ocean project varies their
relative levels based on wind settings; the music-driven wave height does not itself
change those wind settings. Music still drives the visuals when its audio is muted.
The ambient default is 10% and the WAV default is 100%. Very high ambient settings
may cause clipping because the original ocean sound can be amplified.

### Lighting and mood

Choose **Inferno** for a red sky, warm sunlight, red water and fiery foam.
The **Original–Inferno** slider blends the two looks continuously, including
the sky, fog, sunlight, water and foam. Moving it resets any custom colors or
sun brightness to the corresponding blend. Editing an individual control marks
the slider **Custom**; its handle remains at the last blend position.
Use the **Sky**, **Sun**, **Water** and **Foam** color buttons and **Sun brightness**
slider to customize the mood. Choosing a sky color replaces the original panoramic
sky with a procedural sky and also changes fog color. With the original panorama,
the sky swatch shows its fog color rather than representing the multicolored image;
between presets it is an approximate color, not the blended sky image.
Choose **Original ocean** to
restore the original sky, fog, sunlight, water and foam. Changes apply immediately,
including during music playback.
These controls are application code; they do not modify the GodotOceanWaves checkout.

### Object impact ripples

Open **Ripples...** and select **Enable ripples** to add impact waves to
the FFT ocean. Ripples are off by default. Enabling places the test object's
drop position 12 metres ahead of the camera; **Place drop ahead** moves that
position without clearing existing waves. Waves remain fixed in world coordinates as
the camera moves. Under **Diagnostics: test object**, click **Drop test object** or enable automatic
drops and adjust test-object impact strength/radius. Global ripple normal
strength remains above the diagnostic section.
**Clear all ripples** removes the current waves, including hail and emergence
ripples. Preview pause also pauses the object and ripple simulation.
The dialog shows the active tile count and updates automatically when hail or
emergence enables ripples. The orange test object's automatic-drop controls
do not control instrument emergence or MIDI hail.

This is the sandbox experiment integrated into the app: the test object strikes
the *mean* sea level, not the animated wave surface. It does not simulate
buoyancy, splash particles, arbitrary object collisions, or shoreline
reflections. Large waves, distant views and coarse ocean mesh detail can hide
small ripples. Connected 32 × 32 metre GPU tiles retain the original 0.125 metre
cell spacing and numerical wave equation. Tiles exchange neighboring heights;
new tiles are activated before a wave reaches an unallocated edge. Ocean height
and normal filtering also cross tile seams. There is no rectangular edge fade
or single-patch cutoff in normal operation. Waves decay through damping, and
tiles below 0.1 mm of displacement are recycled rather than retaining
imperceptible tails indefinitely. The two height-field arrays reserve
128 MiB for up to 128 simultaneously active tiles, plus small lookup/activity
buffers. At capacity, a status-bar warning and the tile counter report limited
spreading; existing waves keep evolving and naturally free tiles. New impacts
that need unavailable tiles are rejected atomically, while impacts inside the
existing field remain available. No existing waves are silently erased, and
emergence motion continues if only its decorative ripples cannot fit.
**Clear all ripples** immediately frees the field. Genuine GPU errors still
report failures. Older captured numerical fields retain their original
retirement threshold; new captures save the threshold for repeatable replay.
The GPU simulation uses fixed steps and can slow under sustained low frame rates.

Real-time recording includes ripples. Offline takes snapshot the existing
numerical ripple field and any falling test object without clearing or interrupting
them; subsequent drops and impacts are recorded, including hail that enables
ripples during capture. Ripple settings, drop placement and clear are locked
until that take stops, but manual and automatic drops remain available.
Offline replay restores that field before applying recorded events.
Settings export/import preserves ripple controls and drop
position; older settings and takes without ripples continue to load.

### Cloud objects

Open **Clouds...** and click **Create** to add a volumetric cloud 30 metres ahead
of the camera, with its center at least 8 metres above mean sea level. The default
bounding size is **39.816 m wide, 12 m high, approximately 20.836 m deep**: both
width and depth are 1.2 times the full footprint of the 88-key xylophone,
including the offset of its raised accidental bars. This applies to newly created
clouds; existing and restored sizes are preserved.
Select clouds individually from the dropdown; **Delete** removes the
selected cloud and its light. Up to 16 clouds are supported; no clouds are added
until you create them.

The gear menu's **Cloud rain** tab optionally adds falling droplets beneath
each cloud playing MIDI hail, including during rests and lead-in or trailing
silence. By default, rain stops when that cloud is paused, stopped, or finishes. Each
cloud's approximately oval footprint follows
the cloud's broad lobes rather than the fine wispy detail. The slider changes
the drop rate. Droplets do not strike instruments, trigger individual sounds,
or create ripples. Optional rain ambience is separate from MIDI hail. Droplets are clipped at mean sea level
while water is visible, but do not physically collide with terrain or roofs. The number of droplets is
capped per cloud and their visible fall distance is capped at 200 m to limit
GPU cost; for large clouds, intensity also scales the available droplet budget
so the slider remains effective. **Max drops per cloud** sets the cap from 1 to
262,144 (default 4,096); higher limits increase GPU load for each raining cloud
and may substantially slow rendering.
It is a ceiling, not a fixed count: smaller clouds or lower intensity may use fewer
drops. Cloud rain settings and animation phase are included in scene JSON
and offline takes; importing a scene can override the gear defaults. New takes
record which clouds are hailing for offline replay. Older takes without this
information do not display decorative rain. Older scene files without rain
settings leave the current gear setting unchanged.

- **Move / rotate...** opens the shared direct-manipulation tool described below.
- **Position X/Y/Z** moves the cloud in world metres; Y controls altitude.
  **Place ahead of camera** brings a cloud back into view.
- **Move in view...** closes the dialog and stops automatic flight. Left-click
  and drag a cloud to move it in the camera-facing plane; use Y for precise
  altitude adjustments. Right mouse still controls free flight. Press **Esc**
  to finish, or reopen **Clouds...**. The pick area is the cloud's approximate
  ellipsoid, including its soft, wispy edges.
- **Size X/Y/Z** independently controls width and depth (2-360 m) and height
  (2-80 m).
  **Cloud density** adjusts opacity (0.05-3).
- Each cloud has a point light fixed at its center. **Core light brightness**
  (0-16), **Core light color**, and **Core light range** (1-120 m) apply
  immediately. Brightness 0 switches off both the light and its soft internal
  glow without removing the cloud. The point light also illuminates nearby
  opaque objects; it does not expose a visible bulb.

The clouds are ray-marched 3D density volumes, not billboard images. Their overlapping
lobes, eroded edges and density detail are deterministic and remain attached as
you move them. The shader integrates light through each cloud, approximates
self-shadowing from the scene's sun, and adds attenuated light from the core.
This is not a full weather or physically accurate multiple-scattering simulation.
Clouds do not cast shadows onto the island, collide
with objects, drift with wind, or dissipate. Water's custom shader does not
necessarily respond to local point lights like opaque models do.

Cloud rendering is independent of the ocean's lower-resolution fog grid and its
256 m range. It clips against opaque terrain/buildings and works from inside
the cloud. The bounded 48-step integration can show fine grain at close range.
As with other transparent meshes, intersecting clouds or other transparent
objects can have sorting artifacts; avoid heavily interpenetrating clouds.
Large, overlapping clouds and long-range lights cost GPU time; start with one
or two. Empty scenes retain the original rendering settings and cost.

Settings export/import and offline takes preserve all cloud positions, sizes,
shapes, densities and lights. Older settings/takes without clouds load an empty
cloud list. Cloud geometry editing is locked while that cloud plays MIDI.
Both offline takes and real-time recordings include live cloud edits.

### Moving and rotating scene objects

Open **Move / rotate...** from the main controls, or beside the placement controls
in **Clouds**, **Instruments**, **Torches**, **Bonfire**, **Windmill** or **Scenery**. Select an enabled,
visible object in the dropdown or by clicking its geometry. A gold bounding
outline and colored handles identify the selected object. Opening the tool stops
automatic flight and exits the older click-placement modes.

- **Move:** drag the object across a horizontal plane without changing its
  height, or drag an individual colored axis handle. The green vertical handle
  adjusts height independently. **Screen-plane drag** instead moves across the
  camera-facing plane, including altitude.
- **View-relative** is the default movement frame: arrow keys move left/right
  and horizontally forward/back relative to the camera, not fixed world X/Z.
  **Object-local** follows the object's orientation; **World** uses X/Y/Z.
  **Movement heading** supplies an exact bearing without turning the object:
  0 degrees points along world -Z, with positive angles rotating about world +Y.
- **Rotate:** drag a colored ring, or drag the object to turn about vertical.
  Left/right arrow keys adjust heading, up/down adjust pitch, and Page Up/Down
  adjust roll. Instruments and clouds rotate around their geometry center.
  Surface-mounted fires rotate around their anchored base and support heading only.
  The windmill also rotates around its base and supports heading only, but can
  be moved vertically as well as horizontally.
  Scenery also turns around its base, preserving its original model tilt and scale.
- **Tap an arrow** for one **Nudge m** or **Nudge degrees** increment (defaults
  0.1 m and 1 degree). In Move mode, Page Up/Down adjusts height. Holding a key
  begins continuous movement after a short delay, at an independently set
  **Travel m/s** or **Turn deg/s** speed; it does not enlarge the next tap.
- Hold **Shift** for one-tenth movement/rotation sensitivity, or **Ctrl** for
  five-times sensitivity. Changing modifiers during a drag does not jump back
  toward its starting point. Right mouse still controls camera navigation and
  finishes any current object gesture; camera navigation never also nudges objects.
- **Settings / exact...** expands the compact panel to show continuous speeds,
  movement heading, exact world position and Euler rotation, and optional
  **Snap dragging**. Movement snaps relative to the gesture's start using
  **Nudge m**, while **Angle snap** sets an independent rotation interval.
  Shift temporarily bypasses snapping; keyboard taps always use their own
  selected nudge increment. Collapse the panel again to keep more of the view free.
- Release the mouse or held keys to accept an edit. **Enter** also accepts.
  **Esc** reverts the current gesture; press Esc when idle to leave the tool.
  **Undo / Redo** or **Ctrl+Z / Ctrl+Shift+Z** operate on entire gestures, not
  individual frames. The last 100 transforms are kept for this application
  session. Undo also restores the original Rain Canopy manual-height adjustment
  and an instrument's pre-edit emergence state. Deleted/replaced objects and
  external edits cannot be silently overwritten by stale history.

Torches remain attached to their selected land/water placement surface, and the
bonfire follows dry, fairly level island terrain. They cannot be raised or tilted
with this tool; use their pole/flame-height settings instead. Invalid placements
report an error and retain the last valid pose. Instruments cannot be edited
during rise/lower motion, and playing/conductor-owned clouds retain their geometry
locks. Manually placing an instrument resets its emergence state, just as the
existing position controls do; Undo restores that state.

Scenery follows its selected ground/water surface while moving horizontally.
Use **Scenery → Height offset** to raise or submerge it. Invalid ground or water
placements leave the previous pose intact. Undo restores the original pose and
whether a generated object had been edited.

Typing in numeric fields or using a focused/modal tool window does not move
objects. Transform editing is unavailable during preview pause, ensemble preview,
capture, recording, replay or export. Starting capture/recording/export closes the
tool and accepts the current pose before capture; editor overlays are not part of
the video. Positions and rotations use the existing scene/default/take persistence.
Tool mode, precision/speed preferences and Undo history are session-only. This is
single-object editing; ensemble arrangement and attached figurine offsets retain
their existing dedicated controls.

### Instrument instances

Open **Instruments...** to select, name, enable or delete an instance. Choose
**Mallet instrument**, **Drum pad**, **Upright piano**, or **Acoustic drum kit** and click **Add instrument**
to create another. Up to 16 instances can coexist, including multiple copies of any
type. The initial mallet and drum are both disabled and can also be deleted.
New instances are placed ahead of the camera with a sideways offset to avoid
stacking new receivers on top of each other; **Place ahead** and X/Y/Z move only
the selected instance.

Each instance has independent volume, pose, enabled state and manual drop
clearance. Mallet instances additionally choose **Xylophone** or **Marimba**,
and mallet and piano instances have note-label visibility and a manual note.
Drum pads are separate objects, not a
mode of a mallet instrument. Multiple enabled instruments can physically
intercept hail at the same time; the actual first collision chooses the sound.
Deleting an instance stops only its own audio and removes its colliders; it
does not delete airborne hail or redirect any cloud to a different instrument.

In **Clouds... > MIDI - hail > Launch-map reference**, select the named
instrument instance for that cloud. Any cloud can reference any instance,
including multiple clouds referencing the same one. References are persistent
IDs, not list indices or a canonical instrument. A deleted reference is shown
as missing; an existing calibrated drop pattern can still play, but
recalibration requires choosing an available instance.

In **Clouds...** or **Performance...**, **Place above instrument** centers and
aligns the cloud above the instrument's full footprint, sets clearance, and
calibrates the note map. Width and depth default to 120% of the footprint
(10% margin on each side). Change **General settings > Defaults > Default cloud
footprint (%)** to set the size for future placements and automatic refits;
changing that preference alone does not resize existing clouds.
Turn on **Keep current size** for a custom cloud: placement
uses the same center and clearance without resizing it. Its wispy visible edges
may not cover every corner. Automatic fitting retains the existing height unless the range of playing-surface
heights requires a taller cloud. Its appearance is unchanged.
By default, manually moving or rotating an instrument also refits its linked
ordinary clouds and Rain Canopies. Ordinary clouds receive fresh note maps and
switch off **Aimed hail**, so hail starts at rest directly above each new strike
point instead of travelling sideways. Unrelated clouds and conductor clouds
stay put. A shared canopy continues to cover all its assigned instruments, and
its manual height offset is retained.

Toggle **General settings > Defaults > Auto-adjust clouds / canopies when moving
instruments**, then **Save as default**, to enable or disable this behavior
globally. Existing preference files default to enabled. Turning it off leaves
linked clouds and launch maps unchanged after movement; **Place above
instrument** remains available for an explicit refit.

**Move / rotate...** updates linked clouds as part of the same undoable gesture;
Undo/Redo restores their geometry, calibration and aimed setting along with the
instrument. Stop related cloud/ensemble playback first. Numeric coordinates and
click-placement refit after a short editing delay, or wait with a status message
until playback, preview, recording, capture, export and emergence allow it.
Already airborne hail is never teleported or steered. Scene/take restoration
and rise/lower animation retain their existing placement and replay behavior.

Fitting is unavailable for water, whose surface is
unbounded, and fails if the fitted dimensions exceed the cloud size limits.
Each instrument's fitting profile supplies its bounds and a collider and safe
drop point for each mapped note; multiple notes may share a surface. Actual
collisions, not the map alone, determine the sound. Large clouds can be more
expensive to render.

### Acoustic drum kit

Add an **Acoustic drum kit**, create a cloud, and select the kit under
**Clouds... > MIDI - hail > Launch-map reference**. **Place above instrument**
resizes and positions that cloud around the kit's complete footprint and
calibrates the launch map. Linked clouds refit after manual moves and rotations
when the global auto-adjust option is enabled. Enable
**Include percussion channel (10)** before playing a conventional drum MIDI.

The kit has five drums (kick, snare, two rack toms and floor tom), closed
hi-hat, crash and ride. Their supported General MIDI notes are respectively
36, 38, 48, 45, 41, 42, 49 and 51. Other notes and articulations are skipped,
not substituted. Hail sounds the first playing surface it actually hits;
click a surface for a manual drop, or use **Drop hail** for the kick.
The kick's round footboard is a direct hail target; a kick hit swings the
beater, and cymbals wobble when struck. The hi-hat does not open or close, and
drum heads do not move. Stands, hardware and the throne are visual only.
Simultaneous hits produce independent recorded sounds; the one recording per
piece is volume-scaled by velocity rather than switching velocity layers.

The kit is modelled in code (`drum_kit_mesh.gd`) with red sparkle shells,
chrome hardware, lathed cymbals and a printed front bass head facing away from
the drummer. Glow barely affects its black hardware.

The whole kit is displayed at 3.3 times its original model size, approximately
33 m wide, comparable to the xylophone. Existing saved kits also use the new
size: refit their clouds after loading. Older takes retain their recorded hail
and audio, but show the enlarged kit rather than its original smaller model.

The recorded kit hits are derived from Lars Muldjord's MuldjordKit,
assembled by FreePats, under CC BY 4.0; see
[sample provenance and modifications](../../assets/muldjord-kit/README.md).

### Chromatic saxophone prototype

In **Instruments...**, select **Saxophone (C4-C5)** and choose **Add
instrument**, then left-click dry, fairly level island ground to place it.
Esc cancels without adding an instrument; right mouse still flies while choosing
the spot. Water or unsuitable ground is rejected so you can try another spot.
Use **View selected** to frame it, select a note from the C4-C5 picker, then
**Drop hail** to strike its lever. There are 13 chromatic concert-pitch notes
(MIDI 60-72), each with a hinged lever on a wooden rack and a brass linkage to
the saxophone. **Show note labels** toggles the labels. Place a windmill through
**Windmill...** to supply it with air. All enabled
saxophones automatically connect through the windmill's visible manifold and
leather hoses. In **Windmill...**, use **Manifold outlets (checked = open)** to
shut off individual instruments. The instrument panel shows the shared pressure
or a closed-outlet message rather than a temporary pressure slider. An absent
windmill, empty reservoir or closed outlet is silent;
hail still moves the key. Manual hail holds the key for 0.8 seconds.

Cloud MIDI can target and calibrate to all 13 levers like other instruments;
notes outside concert C4-C5 are skipped. Recalibrate clouds that still have a
saved one-note launch map to target the new levers.
The lever acts only after actual hail contact and stays down for the MIDI
key-held duration, excluding sustain-pedal extension. A missing note-off uses
the 0.8-second manual hold; a zero-length note produces no sustained tone.
The instrument is monophonic: the latest impact releases the earlier lever and
takes over the single voice with its own pitch and held duration. An older note
does not resume when the new note ends. Manual chord drops are rejected.
The timbre uses the original synthesized reed-like tone, pitch-shifted across
the octave; it is not a recorded or physically modeled saxophone. These are
separate note levers, not authentic combination-based saxophone fingering.

Held notes draw air from the shared reservoir, including the short release
envelope. Loudness follows reservoir pressure; recharging can resume a still-held
note. Closing an outlet stops that instrument's sound and air consumption without
releasing its key; reopening can resume a still-held note. Each note uses the same
single-voice air demand, rather than drawing air for every lever. Cloud pause
stops that cloud's air demand, and preview pause freezes both
the instrument and windmill. Disabling or removing a saxophone stops its demand
and removes its hose. Hoses follow instrument and windmill movement, but are
visual connections, not terrain-colliding pipes. Disabled saxophones retain their
outlet settings; removing an instrument removes its outlet.

Scene settings save the selected test note, note-label visibility, reservoir,
sail lock and outlet valves. Older saxophone settings default to C4 and visible
labels. Older settings
without outlet valves default to all outlets open. Older saxophone settings still
load, but their temporary pressure value is no longer used. Performance takes
record the selected note and lever movement, reservoir pressure, sail-lock state,
outlet valves and live audio for replay, without consuming air again. Backward
seeking restores the earlier lever; older boolean-only key poses replay as C4.

#### Saxophone model boundary

In **Instruments...**, use **Saxophone model** to choose **Original prototype**
or **Detailed brass (120% size)**. The original appearance is unchanged. The
detailed model uses one continuous, smooth hollow brass shell through the curved
neck, slim tapered body, tight lower bow and outward-curving flared bell. The
bell leans away from the player/mouthpiece side; its shell clears the main tube,
and its rim, throat band, brace and bow guard follow the revised geometry.
Inner walls and annular
end faces leave the bell genuinely open; a rolled rim finishes its edge. There
are no separate cone joints or a dark disk covering the bell. Its polished brass
material uses metallic shading, subtle procedural roughness variation and a
lacquer-like clearcoat, reflecting the scene's existing sky and lighting.
Body/neck bands, a bell brace, mouthpiece ligature, fitted tone-hole chimneys,
pad cups, pearl touches, hinge-rod posts and a curved bow guard add detail.
Its entire instrument and lever rack are 20% larger, so every hail strike point,
the hose inlet and the sound origin move with the geometry. Both models retain
concert C4-C5, one sounding voice and the same synthesized tone and air demand.
This is a more detailed procedural visual model, not authentic saxophone fingering
or a physical acoustic simulation.

Stop linked MIDI/ensemble playback and the swarm show, finish any held note,
clear all hail, and resume preview before switching. Capture, recording,
replay, export and active emergence also lock model changes. The instrument must
be enabled and playable, not fully submerged. Switching preserves its identity,
placement, volume and manifold valve, and refits/recalibrates linked clouds even
when ordinary movement auto-adjust is off. Proposed hail paths are checked before
applying the refit; an invalid fit restores the previous model. If **Keep current
size** prevents a fit, enlarge the cloud or turn that option off. Existing
emergence management is reset at the retained position; use Rise/apply clearance
or prepare submerged again as appropriate for the new geometry.

Scene settings and performance takes save the exact versioned model ID.
Older settings/takes without a model ID use the original prototype; unknown
models are rejected rather than silently substituted. Replay restores model
geometry before the corresponding lever pose, including backward seeking.

`saxophone.gd` owns
the musical state, audio, note duration, air demand and replay-facing key state.
Its child `saxophone_model.gd` owns the meshes, materials, collision surfaces,
hinged levers, linkages, labels and camera framing. `saxophone_detailed_model.gd`
reuses that physical interface and overrides the cosmetic body and pad layout
to add the larger, more detailed geometry. These visual upgrades retain the
`detailed-v1` model ID, scale, strike targets, hose and sound anchors.

Each note has a model-owned `StrikePoint` marker and collision surface. Collisions
identify the shared saxophone controller, not a separate instrument type.
The model's `AirInlet` and `SoundOrigin` markers supply the hose attachment and
audio position; `ViewTarget` supplies camera framing. Cloud fitting continues to
use the model's actual mesh bounds and note targets. The model uses the existing
instrument origin for placement.

These remain models of one saxophone instrument type, not separate musical types.
World-wide style presets and further instrument variants are not included yet.

### Upright piano

Choose **Upright piano** and **Add instrument** in **Instruments...**. The note
picker, chord button, click-to-drop, cloud MIDI calibration, volume, placement,
emergence and take capture use the same controls as the mallet instrument.
Actual hail contact moves a hinged key; a simplified force-coupled action drives
its hinged hammer, and the hammer's contact with its string triggers the sound.
Sound is not triggered merely by a planned MIDI note. Takes record the key and
hammer poses and live audio; replay does not rerun the action.

The original unbranded cutaway model uses the YUS5's approximate exterior
proportions of 1.52 x 1.31 x 0.65 m, displayed at 10x scale to match Shen's hail.
Its shortened top leaves the keys open from above, the side panels step forward
to support the thickened keybed, and the lower panel and pedals sit back to leave legroom.
The cabinet uses the CC0 Wood066 texture already staged for the bonfire, with a
polished clearcoat. The visible keys are shaped around the black keys; their
simplified collision bodies and the decorative pedals are unchanged in function.
The cabinet is decorative, not a hail collider.
The exposed action is a simplified simulation, not a detailed Yamaha mechanism.
The 88-note sound uses FreePats' CC0 **Upright Piano KW** recordings from a
Kawai upright, with two velocity layers and pitch shifting between sampled roots;
it is not a recording of a YUS5. See the [sample provenance](../../assets/freepats/upright-piano-kw/README.md).
The physical action adds latency beyond the hail contact; tests at 60 physics
steps per second exercise repeated notes and velocities with impacts within
100 ms of the scheduled note, not sample-accurate timing.

MIDI note-offs and sustain-pedal events determine when piano sounds are damped
when **Respect note length (piano dampers)** is enabled; see **Note length**
below. The three visible pedals are decorative, and the SFZ's loop and filter
instructions are not reproduced. Dense repeated notes and moving instruments
can alter physical outcomes.

### Mallet instruments: 88 notes

Select a mallet instance in **Instruments...** and enable it. All MIDI pitches **21-108**
have individual bars and colliders, arranged as 52 natural notes with 36 raised,
recessed accidentals in a familiar piano-style layout. It is placed above mean
sea level, starting 18 metres ahead of the camera.
**View selected** frames the full instrument; choose an **Octave** and **View octave**
for a closer playing view. Both hide the dialog and main panel.
**Left-click a bar** to release hail above it; **Ctrl+U** restores the main
controls. Right mouse still controls flight. Cloud move mode takes precedence
over clicking bars.

Bar lengths follow a uniform, free-free rectangular wooden-beam model, using a
nominal Young's modulus of 16 GPa, density of 900 kg/m3, natural-bar width of 54 mm and
thickness of 18 mm. At real size, C4 is approximately 54.6 cm long and B4 is
39.7 cm. The entire bar geometry is displayed at **10x scale** for the ocean
scene, so those lengths appear as 5.46 m and 3.97 m; collision shapes and note
labels follow the visible dimensions. Length varies with the inverse square
root of frequency: an octave higher requires about 70.7% of the length, not
half. These are nominal proportions, not construction specifications: real
instruments use different woods and often undercut their bars for tuning.
The raised accidentals are narrower for picking clearance. Support rails follow
the bars near their fundamental vibration nodes.

The dialog also offers:

- **Show note labels**, enabled by default, hides or restores all note names on
  the bars without affecting play. The choice is kept for the current session,
  including when the instrument is disabled and re-enabled.
- An octave/note picker and **Drop hail**, plus **Chord: C4 E4 G4** for simultaneous
  drops. The partial end octaves expose only A0-B0 and C8; the default is C4.
- A **Mallet sound** selector for sampled **Xylophone** or **Marimba**.
  Marimba offers a warmer bass option.
- **Manual drop height** of 0.5-8 metres above the bars; default 4 metres, taking about
  0.9 seconds to reach a bar. Sound does **not** start when the button is clicked.
- A separate **Instrument volume** slider, independent of WAV and ocean volume.
- **Instrument glow (selected instance)** works for mallets, drum pads, pianos
  and drum kits. It is **off by default**, including in older saved scenes.
  Choose **Glow on rise / off when lowered** to begin lighting the instrument
  when its rise starts, keep it lit at the surface and during lowering, and
  switch it off when lowering finishes. This also follows ensemble emergence.
  **Prepare submerged** and resetting emergence switch automatic glow off;
  cancelling halfway keeps the stopped instrument lit. **Glow always on** is
  useful for lighting a manually positioned underwater instrument.
  - The color picker selects the emission color; **Glow brightness** ranges
    from 0 to 16 in 0.01 steps (default 2); use values below 0.1 for faint glow.
  - **Glow color blend** ranges from 0 (each surface's original color) to 1
    (the selected color), default 0.6. Surface textures, including piano wood
    grain, also modulate the glow and remain visible at either blend setting.
  - **Glow fade in / out** is 0-5 seconds, default 0.35. Fades follow the rise
    and lower timeline and pause with preview; 0 switches instantly.
  - This is self-illumination of the actual opaque surfaces, not a lamp or
    an x-ray/bloom halo. It preserves hit flashes and does not illuminate
    neighbouring objects. From above water, enable **Underwater visibility**
    in Ocean and adjust clarity/depth as needed; opaque water, foam and
    solid occluders can still hide the instrument.
  - Settings are independent per instance, saved in scenes and instrument
    menu defaults, and retained in takes/offline renders. Configuration locks
    during ensemble preview, take capture, recording, replay and export;
    rise/lower events still drive the recorded glow automatically.
- **Position X/Y/Z** and **Place ahead** move the receiver without moving or
  cancelling airborne hail, changing cloud calibration or stopping MIDI.
- To intercept falling hail with percussion instead, enable or move a separate
  drum pad into its path and move/disable the mallet instance. The pad plays its
  own synthesized sound, not a sample selected by the scheduled MIDI pitch.
- **Clear all hail** stops every cloud, removes all stones and collision
  audio, and clears bar highlights.
- The last actual impact's bar, MIDI pitch number and approximate incoming speed.

Hail uses gravity-driven `RigidBody3D` spheres with continuous collision detection.
The static bar collider actually touched selects the sound, even if a stone
misses its intended target and strikes a different bar. An impact highlights the
bar and starts a polyphonic, spatial mallet tone. Each stone responds only to its
first receiver contact; small rebounds and resting contacts do not add accidental notes.
Stones do not collide with each other, keeping simultaneous drops reliable.
A missed instrument produces no mallet note, but the same stone can fall into
the water and produce a splash and ripple instead.

Sounds use **VCSL recordings by Versilian Studios / Sam Gossner**, bundled under
**CC0 1.0**: 16 xylophone WAVs with two recorded dynamics and 30 marimba WAVs
with three. Collision speed chooses the recorded dynamic and controls gain.
Marimba playback is gain-balanced against xylophone at matching MIDI velocities
so changing **Sound** does not require changing **Instrument volume**. This
compensation leaves the source WAVs unchanged and keeps velocity-controlled
gain and recorded timbres; the shared limiter still protects the output.
The sampler preserves stereo attacks/tails, selects the nearest root and
resamples to concert pitch (A4 = 440 Hz); no matching WAV or network access is
needed. These subsets have one take per pitch/dynamic, not round robins.

The actual sampled root ranges are **G4-C8 for xylophone** and **F2-C7 for
marimba**. Other pitches use resampling; notes outside those ranges are creative
extensions, not recordings of an acoustic 88-key xylophone. In particular,
extreme bass xylophone notes sound deliberately artificial. Sample filename
octaves are not concert-pitch labels; the catalog corrects that offset.
See the [sample pack documentation](../../assets/versilian/vcsl/README.md) for
research comparisons, license, source URLs, checksums and reproduction commands.
This is sample playback, not a simulation of a vibrating wooden bar. There are
128 preallocated mallet voices and a dedicated limited
audio bus. The drum and water have separate limited buses with 64 and 32 voices.
Playback reuses an idle voice first, without cutting off a ringing or paused
voice unnecessarily. When every voice is busy, bounded round-robin replacement
is used; replacing a voice cancels its old fade and resets its ownership, pitch,
gain and position.
The shared physics runtime permits at most 192 live stones. All stones disappear
0.15 seconds after their first contact, after 8 seconds, or after falling
5 metres below mean sea level. Bodies are returned to a reusable pool rather than
destroyed. The pool grows on demand up to 192 bodies and shares sphere meshes,
materials and collision shapes. Inactive bodies are hidden, frozen and have no
collision layers/masks. Checkout resets all per-flight metadata and physical
state, and gives each flight a new identity even when its node is reused.
Clear and per-cloud stop also return hail to the pool. Offline visual hail
uses the same pool without collisions or simulation.
Support frames and island meshes are not hail
receivers. The stand has a fixed height rather than buoyancy or wave-following;
large waves can still pass through it.

Preview pause freezes hail and pauses ringing; resuming restores its motion.
Disabling a receiver leaves airborne hail and existing ringing alone. Bars
default off and only build geometry and load sounds when first enabled, which
may briefly pause the UI.
Both **Real time recording** and **Offline > Capture take** include the live
experiment and actual collision audio.

Manual drops, MIDI file choreography, existing-cloud emission, ocean emergence
and saved instrument defaults are supported.
Start a take at any point in a performance, including with enabled receivers,
active cloud MIDI, airborne hail, or ringing notes. Capture does not restart
playback, change trajectories, or clear existing ripples. Manual hail, MIDI
transport, and instrument/cloud controls remain available during capture.
Instrument movement, enable state, creation/deletion, airborne trajectories,
and mallet hit flashes are recorded for offline playback. Audio comes from the
actual live mix; export does not rerun collisions or synthesize notes again.

#### Compact performance panel

Open **Performance...** for a non-modal, scrollable performance desk. The
advanced **Clouds...** and **Instruments...** menus remain available alongside it.
It uses the same per-instance controllers, not a second playback engine:

1. Select an instrument and enable **On**. Select a cloud or press **New**.
2. Press **Use as reference** to assign that instrument to this cloud. Instrument
   selection otherwise only chooses which receiver the panel edits; it does not
   silently retarget an active MIDI performer.
3. **Choose MIDI...**, set cloud drop height, then **Place above instrument**.
   Placement captures the launch map; **Calibrate** refreshes it without moving
   the cloud. As in the advanced menu, placement/calibration require a stable,
   enabled reference and stopped cloud.
4. Configure **Loop**, **Aimed hail** and **Ignore velocity**, then use
   **Play / Pause / Stop**. The filename, reference and transport progress appear
   below the controls. Advanced percussion/silence options stay in **Clouds...**.
5. Adjust emergence duration, exact clearance, submerged margin and droplet
   amount; apply **Prepare submerged**, **Rise / apply clearance** or
   **Lower / apply depth**. These remain independent of MIDI transport.
6. Use **Drop hail**, manual hail height, mallet timbre and instrument volume.
   Volumes range from 0 (mute) to 1. **Clear all hail** stops all clouds and
   their ringing, not just the selected one.
   **Instrument glow**, below instrument volume, edits only the selected
   instrument: choose off, glow on rise/off when lowered, or always on; adjust
   color, brightness (0-16 in 0.01 steps), color blend and fade duration.
   These share the advanced Instruments menu settings, follow instrument
   selection and are locked during ensemble preview, capture, recording,
   replay and export. Changing glow does not change the instrument's texture.
7. Select a **Weather** preset and transition duration, then **Apply**.
   **Snow amount (%)** controls decorative snowfall; **Hold weather** stops
   an unfinished transition, and **Off** restores manual mood controls.
8. **Capture take...**, **Stop take** and **Render take...** use the existing
   take picker and export options. The panel displays capture/export progress
   and active/allocated/ready hail counts.

The **Ensemble** section operates conductors already configured in
**Clouds... → Conductor**; setup and routing remain there. Select the conductor
independently of the solo cloud, then use **Play ensemble**, **Pause / Resume**,
**Stop**, **Loop ensemble**, **Rise ensemble** and **Lower ensemble**. Transport
includes ordinary musician clouds and Rain Canopy routes; group emergence moves
their assigned instruments, including during playback when the existing motion
guards permit it. **Ensemble rise / lower (s)** sets the duration for every
assigned instrument, including Rain Canopy players: 0.2-60 seconds, with smaller
values moving faster. **Mixed** means their current durations differ; edit the
value or press **Apply to all** to share the displayed duration. This changes
the existing per-instrument settings, saved with scenes, not their positions.
The control follows individual duration edits and is unavailable while group
motion is blocked or already running.
The master dB gain, per-instrument trims, **Auto level** and
**Reset trims** use the conductor's existing mixer. Its mix is saved in scenes
and takes, and is locked during capture, recording, replay and export.

Enable **Camera navigation while Performance is focused** to use W/A/S/D, Q/E
and Shift and hold the right mouse button to look without clicking the scene.
The mouse wheel still scrolls the panel; change flight speed over the scene.
Text fields and other focused windows take priority. Navigation mode turns off
when Performance closes, and automatic flight and export retain camera control.

The **Global rain, hail and water** section controls cloud rain, rain ambience,
idle canopy rain, ambience volume, hail water splash volume and **Hail glow
brightness** (0-16 in 0.01 steps; 0 restores natural lighting). Adjust brightness
while MIDI plays to compare visibility in different scenes; it shares
**Settings > Hail** without changing hail color or size. These controls are shared
across all clouds, not just the selected ensemble. Changes apply immediately,
including to Rain Canopy clouds, but are locked during capture, recording, replay
and export. Rain settings, hail appearance and splash volume are included in
scenes and takes; save their defaults in General settings for future sessions.

Controls follow changes made in advanced menus while preserving focused typed
edits. The MIDI picker stays bound to the cloud that opened it, even if another
cloud is selected before choosing the file. Water volume and the global
full-ring-out toggle are live session controls; the recorded WAV preserves their
audible result. Persistent ring-out/quiet-tail defaults remain in Settings.
This is manual performance control, not the deferred high-level animation DSL.

#### Weather presets and song cues

The **Weather...** panel provides direct controls for wind speed (0-50 m/s),
wind travel heading, cloud coverage, snowfall, fog density, and sky/horizon/cloud
colors. Apply a preset first to enable weather. Wind heading uses world
coordinates: 0 degrees travels toward -Z, 90 toward +X; it is not the
meteorological "wind from" direction. A heading selected at zero speed is
retained when wind resumes.

Direct edits apply immediately to the existing shared weather state. They do
not cancel transitions of unrelated properties, and a new preset transitions
to its own values. **Snowfall (%)** sets precipitation independently of the
preset; **Snow strength multiplier (%)** scales it, matching the existing
Performance snow control. Snow remains decorative, separate from MIDI hail.
The dedicated panel defaults to a 10-second transition; the existing
Performance preset controls remain available and use the same weather object.

**Use shared weather wind for ocean waves** connects the same weather wind to
the ocean FFT spectra as well as the windmill, drifting sky clouds and snow.
It is on for new weather sessions. Wave wind speed and travel direction ease
toward the shared wind with a two-second response time, updating spectrum
parameters at most twice per second. Changes reuse the existing GPU pipelines,
maps, spectrum seeds and wave phases; they do not rebuild the whole generator.
Calm wind lets the generated wind sea subside gradually, not instantly flatten.
Fetch, swell, spread, detail, wave scales and music modulation remain available;
this is an artistic wind-sea response, not an independent physical swell model.

While shared wind is active, the Ocean panel's cascade wind fields are disabled.
Their underlying settings are retained in scene exports and defaults. Turning
the shared-wind checkbox off, or turning weather off, restores those settings.
Older scenes and takes without this checkbox's saved state keep independent
ocean wind until explicitly opted in. Saved scenes and weather tracks include
the wave-response anchor so replay and backward seeking reproduce it.

The shared wind API uses m/s, with 10 m/s per legacy weather-vector unit as an
artistic calibration, preserving existing preset motion rather than claiming a
measured physical simulation. Ocean direction conversion accounts for the
vendor FFT's transposed axes and phase convention.

The panels offer four art-directed looks, without a full
meteorological simulation:

- **Clear Day:** blue sky, sparse drifting clouds, high warm sunlight and gentler
  waves.
- **Winter Snow:** cool overcast lighting, mist, blue-gray water and wind-blown
  flakes. Snow is decorative: it does not strike instruments, consume the hail
  pool, trigger audio, or create water ripples. MIDI hail continues independently.
- **Sunrise:** by default starts a new dawn cue with the sun seven degrees below
  the horizon, then raises it to eighteen degrees while warming the sky, water and lighting.
  Applying Sunrise deliberately restarts dawn rather than fading from noon;
  choose the duration to fit an introduction or musical crescendo.
- **Moonlit Night:** a dark blue sky, sparse clouds, subdued ambient water
  lighting and an enabled Moon. It moves the Sun below the horizon, sets its
  energy to zero, and exits a fixed solar elevation override. Moon composition
  and lunar phase are retained.

Transitions use eased interpolation over **0-3600 seconds**; zero applies the
final look immediately. The panel defaults to 30 seconds. Applying another
preset replaces the current transition. **Hold weather** preserves the current
lighting and snow amount while clouds/flakes continue moving; **Off** hides snow
and restores the preceding mood, sunlight orientation and unscaled wave settings.
Weather owns sky/colors/brightness while enabled, so conflicting mood controls
are disabled. Existing advanced ocean controls and music-driven wave response
still compose with the weather's amplitude factor. Shared wind updates FFT
spectra without reallocating their GPU resources. Preview pause freezes the
weather clock and wave-wind response too.

The first activation replaces the original panoramic sky with a procedural sky.
Weather clouds are part of that sky, not extra MIDI-emitting cloud objects.
The detailed ocean follows the camera, with its outermost mesh rim projected to
the perspective horizon rather than ending at a visible 256m boundary. Distant
water fades to a flat surface and retains correct terrain occlusion, so sunrise
meets the waterline without a sky-colored gap. This does not require spherical
geometry, more mesh vertices, or a larger FFT simulation.
Direct sunlight on water and weather fog's sun scattering fade out at the world
horizon, eliminating below-horizon glitter and mirrored reflection artifacts.
Twilight sky and ambient lighting remain visible; local lights still work at night.
Snow uses one bounded 6,144-instance mesh with seeded analytic trajectories in a
camera-centered volume, depth testing and no shadows or per-flake physics.
Its phase is anchored in world space so moving the camera does not drag the snow.
Flakes fade below mean sea level and at the volume edges. They do not accumulate
on terrain, freeze the ocean, or collide with roofs/instruments. Exponential mist
replaces volumetric fog while weather is active to keep GPU cost bounded.

Weather is off at startup unless restored from imported scene settings or a
main-header **Save as default** snapshot.
**Export settings / Import settings** preserve the active look, direct edits,
transition, snow amount and seed; older settings without weather remain supported.
Recorded weather tracks retain these edits and wind drift during replay.
Mood's **Save as default** saves the pre-weather mood, not the active weather cue.

##### Composing the sun for a beach or hut view

The **Sun positioning (world-fixed)** section in **Performance...** provides:

- **Horizon direction (deg):** a slider and precise numeric input over 0-360
  degrees. Zero points along world -Z; 90 points along +X. Editing overrides
  preset direction, and subsequent weather changes retain the override.
- **Use camera heading:** aim toward the desired horizon location and click.
  Camera pitch is ignored; looking straight up/down reports an error instead of
  choosing an arbitrary heading. The captured direction stays fixed in the world
  when the camera moves. The visible sun, directional lighting, and water
  highlights use the same light direction.
- **Fixed elevation (deg):** edit to hold the sun at a chosen elevation from
  -15 to 85 degrees. Editing enables **Override**; uncheck it to return to the
  weather's elevation. This fixes the sun's height, not the rest of the lighting;
  use **Hold weather** to freeze an unfinished lighting transition too.
- **Sunrise start / end (deg):** customize the animated height range; the end
  must be higher than the start. Edits update an active or held sunrise without
  resetting its progress.
- **Sunrise preview (%):** scrub the complete dawn-to-morning look and hold any
  moment for framing. This enables Sunrise if weather was off and selects it
  for the next Apply. **Preview sunrise** also applies the displayed progress,
  including zero for a held dawn without first moving the slider.
  Use a positive duration above; zero remains valid for
  instantaneous **Apply**, but cannot be used for scrubbing.
- **Resume sunrise:** continue an unfinished held sunrise without jumping,
  using the duration from its last Apply/preview. **Apply** restarts at dawn
  instead. Applying or scrubbing Sunrise turns off fixed elevation so the sun
  can animate. If fixed elevation was enabled afterward, uncheck **Override**
  before resuming.
- **Reset sun positioning:** restore preset direction, automatic elevation,
  and the default -7/18-degree sunrise range, without restarting the current
  lighting transition or changing held progress.
- **Sun size:** choose **Earth-realistic** for the Earth's approximate annual
  0.524-0.542-degree diameter range, or **Artistic** for 0.05-10 degrees.
  Switching back to Earth-realistic clamps the current diameter to that range.
- **Angular diameter (deg):** adjust the solar disk with the slider or numeric
  input. The default is 0.53 degrees. Its angular boundary follows
  `diameter = 2 * asin(sun radius / distance)` and perspective projection:
  narrowing camera FOV makes it larger in the frame without changing its angle.
  The disk sets progressively behind the ocean horizon, rather than disappearing
  as soon as its center passes the waterline.
- **Sun glow strength:** independently scale the artistic atmospheric halo from
  0 to 3; zero removes the halo, not the disk. **Reset to Earth size** restores
  Earth-realistic mode, 0.53-degree diameter and default glow, without changing
  sun direction, elevation or the weather transition.

Sun sizing models angular geometry, not a complete atmospheric or area-light
simulation. Disk resizing preserves direct sunlight intensity and does not widen
the current water-specular lobe or change shadow softness. The disk is excluded
from sky-based indirect lighting to avoid counting the direct sun twice; its
visible surface brightness stays fixed, so a larger disk occupies more bright
pixels, not more direct illumination. Glow can still affect sky reflections.
There is no atmospheric refraction, limb darkening or automatic orbital animation.

For a beach-and-hut composition, first find the desired viewpoint, aim briefly
toward the intended sun location, click **Use camera heading**, and return to
your framing. Scrub **Sunrise preview** to choose a moment, then hold it or resume
for a timed shot. Settings export/import and offline takes preserve the
direction, elevation mode, custom endpoints, held progress, sun diameter, sizing
mode and glow. Direction, elevation and sizing can also be prepared while weather is Off; they become
visible when weather is enabled. Off still restores the original manual mood
and sun orientation, retaining the composition for the next weather cue.

Scripts can call `$Weather.set_preset("winter_snow", 8.0)`,
`$Weather.set_preset("clear_day", 12.0)`,
`$Weather.set_preset("sunrise", 45.0)`,
`$Weather.set_snow_strength(0.5)` and `$Weather.disable()`.
These commands return `""` on success or an explicit error message; handle the
returned error. `$Weather.cancel()` holds a transition. Connect `started(preset)`
and `finished(preset, completed, message)` before issuing commands when observing
completion, including instantaneous transitions. Replacing/holding an active
transition reports cancellation. Weather remains editable during take capture,
but not during paused preview or offline replay/rendering.

Sun composition commands also return an error string (`""` on success):
`set_sun_direction(200.0)`, `use_camera_heading()`,
`set_sun_elevation(12.0)`, `set_fixed_elevation(false)`,
`set_sunrise_range(-5.0, 25.0)`, `preview_sunrise(0.4, 30.0)`,
`resume_sunrise()`, `reset_sun_position()`, `set_sun_size_mode("artistic")`,
`set_sun_diameter(2.0)`, `set_sun_glow(0.5)` and `reset_sun_size()`, all on `$Weather`.
Preview progress is a fraction from 0 to 1; duration is in seconds.
Resuming emits `started` again and eventually `finished`; a held preview itself
does not start a timed operation. Existing version-4 weather recordings without
sun-positioning, appearance or hold fields remain readable without inheriting
overrides from the current scene; missing appearance defaults to Earth size.

Choose cues explicitly for a song, or issue these commands from a script.
There is no automatic Christmas/epic-song classifier, song-cue editor, storm
simulation or animation DSL in this implementation.

##### Stars and the real sky

Open the **gear > Stars** tab and enable **Show stars**, then choose
**Performance... > Weather > Moonlit Night > Apply**. Stars are visible only
while weather is enabled and fade out as the Sun rises. Weather clouds and the
Moon hide stars behind them. The sky's compass is world -Z = north and +X = east.

Enter observer latitude and longitude in degrees (north and east positive),
and UTC as `YYYY-MM-DDTHH:MM:SSZ` from 1900 through 2100. The defaults are
0 degrees latitude/longitude and `2026-01-01T00:00:00Z`; no location service or
network connection is used. **Advance the star map with time** rotates the sky
at the sidereal rate while weather is active; preview pause freezes it, and
weather Off stops its clock. A new UTC value resets elapsed sky time. Switching
rendering mode, location or brightness does not rewind the clock.

**NASA texture** displays the static 4K full-sky map. **Individual twinkle**
adds independently varying brightness for resolved bright-star components;
the **Twinkle strength** control sets the variation, while **Star brightness**
controls the entire map. Raise **Minimum brightness** to hide dimmer areas in
either mode; 0 shows the full map, and higher values progressively reduce it.
The threshold uses sampled map brightness before the brightness and twinkle
controls, not astronomical magnitude. It filters pixels rather than catalog
stars, so it can also remove the Milky Way and dim edges of bright stars.
The original source includes very faint stars and the
Milky Way. Very faint stars remain static, and close or overlapping stars may
share a twinkle phase at this resolution. Twinkling is decorative and does not
change the sky reflection cubemap. Loading the star maps uses additional GPU
memory; detailed mode adds GPU work. The sky is world-fixed, not attached to
the camera.

The map uses J2000 celestial coordinates and an approximate sidereal transform,
not a precision planetarium: stellar proper motion, precession, atmospheric
refraction and real-time ephemerides are not modeled. The artistic Sun and Moon
are positioned independently and need not match the chosen location or time.
Scene settings and offline takes preserve the star settings and animation
progress. Older scene files retain the current gear setting; older weather
tracks without star data replay with stars off.

The 4K celestial maps come from NASA's
[Deep Star Maps 2020](https://science.nasa.gov/svs/deep-star-maps-2020/).
The bundled source data, derived phase map, credits, checksums and reuse
considerations are documented in [`../../assets/stars/`](../../assets/stars/README.md).
The build stages the files locally; running Shen does not download them.

##### Textured Moon, phases and rise/set

Restart Shen after building, then choose **Performance... > Weather > Moonlit
Night > Apply** (use 0 seconds for an instant night look). The **Moon
(world-fixed)** section controls a separate Moon; it can also appear in the
other weather presets. Moon **On** alone does not enable weather. Like the
Sun, composition can be prepared while weather is Off and is restored by
settings imports and offline takes.

- **Moon heading / Use camera heading:** the same 0-degree world -Z,
  90-degree +X convention as the Sun. The position stays fixed in the world
  when the camera moves. Camera alignment ignores pitch and rejects vertical aim.
- **Moon elevation:** manual placement from -15 to 85 degrees. Editing stops
  any running/held Moon motion.
- **Moon diameter / Earth size:** angular diameter calibrated at the view center;
  default 0.518 degrees, with an artistic range of 0.05-10 degrees. Earth's
  approximate real orbital range is 0.488-0.568 degrees. Narrow the camera FOV
  to obtain a telephoto view. Size does not change shadow softness or water
  reflection width. The visible disk and halo compensate flat-screen perspective
  stretching: they stay round and keep the same apparent size as you pan, tilt
  or roll the camera at a fixed FOV. The center remains at its world-fixed heading
  and elevation, not attached to the camera. This is a perceptual presentation
  choice rather than the edge stretching of an uncorrected rectilinear lens.
- **Moon phase / Lunar cycle:** presets or a continuous cycle percentage:
  0/100 = New, 25 = First quarter, 50 = Full, 75 = Last quarter. Waxing
  illuminates the right side at zero tilt; waning illuminates the left.
  A sphere-lit terminator produces crescents and gibbous phases, rather than
  scaling or sliding an image.
- **Moon tilt:** rotates the lunar pole, surface markings and illuminated limb
  together, for either hemisphere's scene composition.
- **Surface detail:** controls surface-marking contrast from 0 (smooth average
  albedo) to 1 (full texture detail), independently of lunar phase. The new-scene
  default is 0.6 so the Moon is less like a sharply printed map.
- **Surface softness:** 0-5 levels of texture mip blur, plus a gently softened
  disk edge. Default 1; increase for a less telescopic look. The build explicitly
  generates the lunar texture mipmaps required by this control.
- **Atmospheric haze:** optical depth from 0 (clear) to 1, default 0.03.
  A Kasten-Young air-mass approximation makes attenuation stronger near the
  horizon. Haze reduces surface contrast and dims the disk, glow and direct
  moonlight together; it does not recolor the rest of the night sky.
- **Moon color / Natural, Warm, Amber, Blood red:** quick color starting points,
  or use the color picker for any RGB/HSV/hex tint. These presets change color
  and enable linking, not phase, size, motion, brightness or detail.
- **Link glow and scene lighting to Moon color:** enabled by default so tinting
  the Moon also tints its atmospheric halo and directional moonlight, including
  water highlights and lit scenery. Uncheck to customize **Moon glow color**
  and **Moonlight color** independently. Unlinking copies the current Moon
  tint to both controls so it does not jump to a different look.
- **Reset Moon appearance:** restores gentler detail/softness/haze defaults and
  natural linked colors without changing phase, position, motion or brightness.
- **Moon brightness / Earthshine / Moon glow:** independent disk brightness,
  faint dark-side illumination, and atmospheric halo. Set Earthshine to zero
  for a fully dark New Moon. Glow scales with illuminated fraction.
- **Moonlight energy:** art-directed direct lighting at Full Moon, reduced by
  a Lambertian phase function and faded to zero at the horizon. The disk is
  not baked into sky reflections as a duplicate light. Partial disk visibility
  at the horizon does not cause underwater or below-horizon direct lighting.
- **Lower / Upper elevation:** ascending endpoints for both trajectories.
  **Moonrise** travels lower to upper; **Moonset** reverses them at the chosen
  world heading. Use different headings for separately staged rise/set shots.
- **Moon motion / Start:** choose rise/set and 0-3600 seconds. Zero jumps to
  the endpoint. **Moon preview (%) / Preview Moon** scrubs and holds a pose,
  using a positive duration; **Hold Moon / Resume Moon** operate independently
  of **Hold weather** and solar transitions. Preview pause freezes both.
- **Reset Moon:** restores all Moon defaults and switches the Moon off.
  **Earth size** only resets angular diameter.

The bundled 2K map comes from NASA's
[CGI Moon Kit](https://science.nasa.gov/svs/cgi-moon-kit/), using LRO/LROC/LOLA
data. The original, source acknowledgment, checksum and reuse terms are in
[`../../assets/moon/`](../../assets/moon/README.md). NASA's media guidelines
permit this simulation use with acknowledgment and no implied endorsement;
the map is not represented as CC0. The build copies the map and its notice into
the runtime, with no network download when running the application.

This is a manually composed scene, not an ephemeris: phase, lunar tilt and
solar/lunar directions are independent, with no date, observer latitude,
astronomical orbit, libration, eclipse or atmospheric-refraction calculation.
Surface shading uses a smooth sphere and Lambert illumination, not crater
displacement, photometric opposition surge or fully physical lunar illuminance.
No automatic lunar-month animation is applied.
Clear terrestrial skies can still show substantial lunar detail, especially
with a telephoto view. Atmospheric seeing softens fine structure, while haze
reduces contrast and extinction changes apparent brightness/color. The softness
control is an artistic filter, not an arcsecond-calibrated turbulent atmosphere
or animated distortion. Haze is an achromatic approximation; choose a warm/red
tint manually for horizon, dust, smoke or blood-Moon-style compositions. The
Blood red preset is not a simulation of Earth's eclipse shadow. The existing
weather ambient sky/water colors are not recolored by the Moon tint.

For a softer look, start with detail 0.3-0.6, softness 1-2, and haze 0.03-0.1.
Use **Blood red** with linked colors for a consistent disk, halo and moonlight;
adjust existing brightness/glow/energy controls to taste.

Scripts use `$Weather.moon.set_parameter("phase", 0.25)` (cycle fraction),
`set_parameter("direction", 120.0)`, `set_parameter("diameter", 2.0)`,
`set_enabled(true)`, `use_camera_heading()`,
`start_motion("rise", 30.0)`, `start_motion("set", 30.0, 0.5, true)` (held
preview), `hold_motion()`, `resume_motion()` and `reset_settings()`. Each returns
`""` on success or an error to handle. Weather must be enabled to start/preview
motion. Edits are allowed during take capture, but blocked during preview
pause and offline replay. Legacy weather snapshots without Moon state default
to Moon off; recordings preserve phases, motion direction, endpoints and exact
held progress, including backward and repeated seeks.
Appearance commands include `set_parameter("detail", 0.4)`,
`set_parameter("softness", 2.0)`, `set_parameter("haze", 0.05)`,
`set_palette("Blood red")`, `set_color("color", Color(1.0, 0.6, 0.3))`,
`set_link_colors(false)`, `set_color("glow_color", Color(1.0, 0.3, 0.1))`,
`set_color("light_color", Color(0.8, 0.2, 0.1))` and `reset_appearance()`.
These return error strings too. Colors must be opaque RGB values in 0-1;
unlink before editing auxiliary colors. Settings and takes preserve all
appearance values. Original Moon snapshots without these optional fields keep
their original full-detail, zero-softness/zero-haze style and independent
lighting colors; **Reset Moon appearance** opts them into the gentler defaults.

#### Ocean emergence and script-facing commands

Select an enabled mallet or drum in **Instruments...** and use its **Ocean
emergence** controls:

- **Prepare submerged:** move the entire model below mean sea level. This is
  setup, not an animated lowering; the next Rise uses the configured clearance.
- **Rise / apply clearance:** smoothly move to the configured surface clearance.
  On a previously unmanaged instrument, this first prepares it below water.
  It also adjusts an already surfaced instrument, upward or downward.
- **Lower / apply depth:** smoothly move beneath the water, including during MIDI
  loops. It also reapplies a changed margin to an already submerged instrument.
- **Cancel motion:** stop at the current pose and report cancellation. A
  partially emerged instrument can still receive physical hail at its held pose.
- **Rise / lower duration:** 0.2-60 seconds, default 4. A script's one-off
  duration override does not change this saved default.
- **Surface clearance:** exact lowest playing-point height above **mean** water,
  0.5-30 m, default 4. Increasing and decreasing it both take effect on the next
  Rise. This replaces the earlier minimum-height behavior that retained a higher
  previous pose.
- **Submerged margin:** 0.5-10 m, default 1, measured from the highest part of
  conservative model bounds (including 0.3 m safety padding), not its origin.
- **Water droplets (%, 0 = off):** per-instance spray density, adjustable during
  motion. 0% disables droplets, 100% retains the original capacity (up to 96 droplets),
  and 200% doubles it. This does not change ocean ripples, animation timing or
  physical hail. **Save as default**, scene JSON and takes retain the amount;
  older settings and takes without this field use 100%.

Horizontal position and rotation are preserved. Thin, translucent water
streaks (decorative droplets, not physical hail) shed from the actual mesh edges
of individual bars, rails and legs, not an enclosing rectangle. Waterline
spray and numerical ripple impulses follow the mesh's intersection with mean
sea level, including rotated instruments and the gaps between their parts.
Drops disappear below water instead of creating underwater spray.
Effects enable ripples when needed, without
clearing existing waves. This is a controlled vertical platform animation,
not buoyancy, fluid displacement or GPU-wave collision. Increase clearance
for rougher wave presets; individual wave crests are not tracked or bounded.

Editing a setting alone does not move an instrument. Press **Rise / apply
clearance**, **Lower / apply depth** or **Prepare submerged** to apply the
corresponding target. Typed numeric edits are committed before these actions
and on focus loss; another instrument's completion will not erase an edit
in progress. Targets and timing are fixed for an accepted command, while water
droplet amount remains adjustable during motion. Reapplying an unchanged target
reports that the instrument is already there.

The UI and future animation scripting use the same per-instance controller,
[instrument_emergence.gd](instrument_emergence.gd), reached by persistent ID:

```gdscript
var receiver = app.get_node("Instruments").get_instrument("xylophone")
var motion = receiver.emergence
var error: String = motion.rise(4.0)
if not error.is_empty():
    push_error(error)
    return
var result: Array = await motion.finished
if not result[1]:
    push_error(result[2])
    return
# Place/calibrate a new cloud here; existing MIDI may keep running.
```

Public commands are `prepare_submerged() -> String`, `rise(seconds = -1) ->
String`, `lower(seconds = -1) -> String`, and `cancel(reason = "...") -> void`.
Omitting the duration uses the instance setting. Empty command results mean
accepted; errors are explicit and produce no completion event.
`duration` is the saved default; `motion_duration` records the accepted command's
timing. Older scenes/takes without `motion_duration` use their original duration.
Each accepted rise/lower emits `started(action)` and exactly one
`finished(action, completed, message)`, including cancellation. Actions are
`"rising"` / `"lowering"`. `is_active()`, `is_playable()`, `accepts_hail()` and `state` permit
inspection. Independent instance controllers support parallel motion; a
future orchestrator should subscribe to all terminal signals before starting
parallel commands, then join their results. No DSL or automatic performance
sequencer is included yet.

Overlapping motion commands on one instance are rejected, but its referencing
MIDI can keep running during preparation, rising, lowering and cancellation.
A cloud with an existing launch map can also start while its reference is
submerged or moving. The MIDI clock, calibrated map and airborne trajectories
are not reset, retimed or steered to follow the instrument. Rising/lowering
instruments receive real hail collisions, so higher surfaces intercept stones
sooner and lower surfaces later. Water intercepts unobstructed stones at mean
sea level, producing splashes rather than fabricated instrument notes; fully
submerged instruments have their colliders disabled.

Cloud placement/calibration and manual hail still require a stable emerged
instrument (`is_playable()`). Calibrate the cloud at the desired surface pose
before preparing the instrument below water. A cloud without a saved launch
map cannot auto-calibrate against a submerged, moving or cancelled reference.
Existing patterns are never silently moved. Physical hail eligibility
(`accepts_hail()`) is independent of readiness for these setup operations.
Preview pause freezes motion and effects. Disabling/deleting an instrument,
manual placement or scene import cancels its live operation; commands are
blocked during offline replay/rendering.

Scene JSON and instrument defaults retain emergence parameters, submerged
poses and the surface destination. Reloading a mid-animation scene holds its
current pose (no autoplay); Rise/Lower can continue from there. Older settings
without emergence fields retain their original free-placement behavior.
Real-time video and offline take capture support live emergence. Takes retain
poses, ripple events and deterministic droplet state; offline replay restores
and interpolates that visual state rather than rerunning the animation.

#### MIDI-choreographed impacts

##### Conducting multiple instrument clouds

1. Enable the instruments and create a separate musician cloud for each one.
   In each musician cloud's **MIDI - hail** tab, choose its instrument as the
   launch-map reference and use **Place above instrument**.
2. Create another cloud, select its **Conductor** tab, and enable **Use this
   cloud as a conductor**. This cloud coordinates the others rather than
   emitting its own MIDI hail.
3. Use **Choose MIDI...** once on the conductor. Select the musician clouds in
   the list and configure their **Channels** and **Tracks**. Both use 1-based
   numbers; `*` means all, and comma-separated numbers select several. Channels
   also accept `melodic`, meaning every channel except percussion channel 10.
   Track numbers include every MIDI track, including a tempo-only track.
   Each musician's **Offset (ms)** advances notes when negative and delays them
   when positive, from -1000 to 1000 ms (default 0). For example, try -50 ms
   on a piano to compensate for its hammer action. Calibrate the instrument's
   cloud after moving it; this adjustment is not a substitute for calibration.
4. Click **Play ensemble**. **Pause**, **Stop**, and **Loop ensemble** control
   all selected musicians together. The conductor uses a common timeline and
   enough pre-roll for the longest hail flight. Impacts are quantized to physics
   steps and actual collisions; they are not sample-accurate.

For `cloudline_groove.mid`, assign `melodic` to the mallet cloud and `10` to
the drum-kit cloud, leaving both track filters as `*`. Those are the defaults
when selecting mallet and drum-kit clouds. Channel and track filters are both
applied if specified; notes outside a musician's launch map are skipped and
counted. An instrument whose route matches no notes, or whose matching notes
are all outside its range, is skipped with a warning while other routes play.
If no routes can play, playback reports an error. A cloud may be assigned to
more than one conductor, but only one can use it at a time. Missing, disabled,
busy, or otherwise unplayable musicians prevent the
ensemble from starting; stopping or removing a musician stops the ensemble.
The conductor's score, cloud assignments, filters, timing offsets and loop setting are saved
with cloud settings, but playback does not resume automatically after loading.
Individual musician loop and custom-silence settings do not apply while
conducted; their calibration, trajectory mode and velocity settings still do.
Standalone **MIDI - hail** controls remain available on non-conductor clouds.

Set **Ensemble volume (dB)** for the whole score and **Instrument volume trims
(dB)** for individual assigned instruments. The gains add: for example, set the
drum kit to **+6 dB** to bring up a distant kit without raising the piano.
**0 dB** leaves the level unchanged. The mix preserves MIDI velocity and
distance attenuation; it does not affect standalone hail, water impacts, or
ambient audio. Adjust the mix while rehearsing to hear the difference on both
ringing and upcoming notes. The mix is saved with scenes and takes and is locked
during capture, recording, replay, and export.

Click **Auto level** to replace the trims with a distance-based balance for the
current camera position. It leaves the master alone, retains spatial panning,
and skips muted or out-of-range instruments. This is a starting point, not a
loudness measurement: fine-tune the trims by ear, and rerun it if you move the
camera and want to rebalance.
Click **Reset trims** to return all instrument trims to **0 dB** without
changing the ensemble volume. This also works during playback.

##### Rain Canopy: one cloud for several instruments

In **General settings → Cloud rain**, enable **Play rain ambience** and set
**Rain volume** to blend two original stereo layers: a soft hiss and rain
pattering on water. Higher rain intensity brings up the water layer. The mix
fades with visible decorative rain, continues through musical rests, and does
not get louder just because more clouds are raining. For a rain-only opening,
enable **Keep Rain Canopies raining while idle**; that starts decorative rain
and its ambience before MIDI hail, and keeps it going after playback. Hail
splashes and instrument impacts remain separate. Scene settings and takes save
these options; faithful export uses the captured audio, and deterministic
score export regenerates the ambience.

Use **Rain color** and **Rain opacity** to tune decorative raindrop visibility
independently of rain intensity and sound. Opacity ranges from 0 (invisible) to
1 (opaque); natural canopies still fade toward their edges. The defaults retain
the original pale blue color and 0.4 opacity. These settings are saved with
general defaults, scenes and takes and do not change MIDI hail or splash effects.
All Cloud rain controls apply immediately, including during MIDI playback.
Close keeps the current scene's rain changes without saving defaults; use
**Save as default** to persist them for future sessions. Other General settings
still require saving, and saving defaults requires MIDI playback to stop.
Rain controls are locked during recording, take capture,
offline export and replay so the recorded appearance and sound remain consistent.

Use **Clouds… → Appearance → Visible** to show or hide a selected cloud, its
light, figurine, and decorative rain. Visibility is saved with the scene and
does not affect MIDI or physical hail. In the **Conductor** tab, **Musician
clouds → Hide all** or **Show all** applies to ordinary musician clouds,
including individual clouds referencing instruments assigned to the Rain
Canopy. It leaves canopy and conductor clouds unchanged.

Enable and position your instruments, then create a musician cloud and a
separate conductor cloud. Load the MIDI on the conductor. In its **Conductor**
tab, select **Rain Canopy N - Instrument** rows with the same cloud number
and set each instrument's channel or track filters. For example, assign both
mallet and piano to channel `1` to double the melody, and the kit to channel
`10`. Each matching instrument plays the note if it is in range, with its own
timing offset. The conductor reports skips per instrument, and every drop
counts toward the shared hail budget. Do not also select the ordinary
**Cloud N** row for that canopy.

The conductor owns these assignments. The canopy refits after idle placement
edits and before **Play ensemble** or ensemble flight. It moves and resizes to
cover the assigned playing surfaces; every note starts directly above its key
or pad with no sideways velocity. In the conductor's **Rain Canopy** controls,
**Compact** (the default) fills the fitted footprint, including its corners.
**Natural cloud** adds taller, rounded lobes and a wider skirt around the
hail-producing core. With cloud rain enabled in the gear menu, the skirt
produces only visual rain, which fades out toward the cloud's edges.
Ensemble flights avoid the hail core but may pass through the outer cloud.

Use **Height offset (m)** to raise or lower the conductor's assigned canopies
relative to their automatic height without moving the instruments. Change the
profile or height between performances. The canopy will not release hail less
than 1 m above its highest playing surface or the water. Manually changing a
canopy cloud's Y position also retains that individual height adjustment when
it refits or starts playing; X/Z and the footprint remain automatically fitted
to the instruments. A manual height that is too low is reported rather than
reset silently, and playback rejects
settings that would require more than six seconds of hail flight. Terrain
and nearby objects don't limit fitting, but the fitted core cannot exceed
360 m on either side. During playback the footprint and launch maps stay fixed,
so lowering an instrument lets its hail fall into the water. Stop playback to
refit after moving the instruments. Assignments, profile and height are saved
in scene settings and takes.

##### Arranging an ensemble and choosing static camera views

In an enabled conductor's tab, select **Arrange ensemble / camera views...**.
Only its assigned instruments and musician clouds are moved; instruments shared
by multiple assigned clouds are arranged once. No MIDI file is required.

1. Choose **Shallow arc** (default) or **Two rows**. The current conductor
   position anchors the layout; **Ensemble heading** determines its direction.
   Piano/mallet instruments occupy the sides and percussion takes central arc
   slots or the rear row.
2. Adjust the minimum edge clearances: **Instrument edge gap** defaults to 6 m,
   **Row edge gap** to 10 m, and **Conductor clearance** to 12 m. Conservative
   **Spacing bounds** defaults to **Instrument-only**, excluding fitted clouds
   and figurines. **Cloud-safe** includes their larger envelopes. Both use
   conservative enclosing horizontal circles, so elongated/off-center instruments
   can still have larger visible gaps. Instrument gaps accept **0 m** upwards in
   **0.1 m** increments; instrument-only spacing allows decorative clouds to overlap.
   The arc tightens/widens as needed so conductor clearance does not mask
   instrument-gap edits. In two rows, instrument gap applies within each row;
   use row gap to separate rows. Controls with no applicable neighbors are
   disabled, and row gap is disabled for the arc.
   Pitch/roll and scale are retained. **Ensemble heights** can preserve current
   elevations or place the ensemble at water level with surfaced/submerged
   instruments. Surface placement uses each instrument's existing playing
   clearance; submerged placement puts its complete bounds below water using its
   submerged margin. Musician clouds stay fitted to the eventual surfaced pose,
   ready for **Rise**; the conductor cloud sits just above mean water.
   Water-level modes disable additive extra elevation. Terrain or unrelated
   geometry conflicts require moving the conductor to clear water, not silently
   lifting instruments away from their water-level targets.
3. Click **Preview arrangement...**. A visible status appears while measurements
   and clearance checks run. Review the proposed positions, then click
   **Apply arrangement**. If ground or unrelated objects conflict, Apply is
   disabled and an explicit **Extra elevation** recommendation is offered.
   **Apply recommendation** only prepares another preview; approve that revised
   arrangement separately. Extra elevation adds to the current heights of the
   conductor and instruments; it is not an absolute target altitude. A successful
   Apply consumes this elevation and resets it to **0 m**, so repeating the
   arrangement with unchanged settings does not keep raising the ensemble.
   A safe preview temporarily moves the actual scene without creating Undo or
   consuming extra elevation. **Preview surfaced/submerged** and
   **Above-/Below-water view** let you inspect both poses and camera angles.
   Toggle **Instrument/conductor bounds** (cyan/pink) and **Cloud envelopes /
   spacing circles** (amber/green) to diagnose apparent gaps. Wires remain visible
   through water; actual underwater visibility uses your ocean clarity settings.
   Drag the compact review window aside if it obscures the ensemble.
   **Cancel** or closing the review restores original geometry, emergence states,
   launch maps and camera/input state; selected arrangement preferences remain
   saved. Every subsequent preview starts from that
   original baseline, preventing cumulative elevation drift. **Apply** keeps the
   approved geometry and selected preview camera. Typed numeric edits are committed
   before previewing/applying; changing settings requires a new preview.
   The review keeps **X/Y/Z** world-coordinate fields, a configurable **Nudge
   step (m)** and **X - / X + / Z - / Z +** controls visible. **Heading / rotation
   (deg)** turns the layout around the conductor and makes the conductor face the
   ensemble; **Turn -15 / Turn +15** provide quick adjustments. Confirm numeric
   edits with Enter or **Update markers** to commit the focused field.
   The conductor **Y** field is editable in every height mode and changes only
   the conductor, not the instruments or musician clouds.
   **Conductor-only height / Y - / Y +** nudges it relative to the instruments,
   using **Nudge step (m)**. Water-level modes provide the base conductor height;
   manual Y movement is added on top and retained when switching base modes.
   Ground/obstruction checks still apply, including when lowering the conductor
   under water. For whole-group movement, use
   **Ensemble height offset (m)** or **Y - / Y +** directly in the review.
   Positive offsets raise and negative offsets lower the conductor, instruments
   and fitted musician clouds together; buttons use **Nudge step (m)**.
   This is available in every height mode, including obstructed previews.
   The offset is relative to the selected base heights (current, surfaced or
   submerged), plus any Extra elevation. It does not change instrument emergence
   clearances/margins: subsequent Rise/Lower commands still use their configured
   water-level targets. Seabed, water/terrain and unrelated-object checks remain
   active; unsafe lowering shows markers and disables Apply. In current-height
   mode, water is also a floor; use a water-level base mode for underwater placement.
   Apply keeps the resulting poses and consumes the preview-only offset; a new
   water-level arrangement recomputes its base heights. Cancel/Undo restore the
   original geometry. **Reset placement** removes movement and height offsets and restores the
   opening heading; it does not reset water-mode or other arrangement settings.
   Rechecking always starts from the original scene, so repeated moves/turns do
   not accumulate lift. Water-mode changes and recommendations retain the current
   movement, heading and inspection camera. Invalid movement keeps the last
   usable preview and shows an error. Selected arrangement preferences remain saved, but Cancel restores
   the original instrument/cloud poses, calibration and camera; Apply keeps the
   final preview and Undo restores the pre-review geometry.

   When obstructed, the review still opens. The real conductor moves to the
   proposed anchor, but real instruments and musician clouds remain unchanged.
   Numbered **red bounds** mark the blocked proposed placement and any intersecting
   unrelated objects. **Orange ground crosses** and vertical lines mark sampled
   water/seabed/terrain conflicts. The numbered summary identifies the affected
   instrument, cloud or figurine and additional vertical clearance needed.
   **Obstructions / ground markers** toggles the overlay; it is visible through
   water.    The **Views and markers** tab offers above/below-water views, marker toggles
   and **Inspect view** presets including top, side and isometric angles.
   Moving/turning keeps the camera and review window fixed; **Frame layout**
   explicitly refits the current view, including below-water views. The
   **Details** tab lists numbered conflicts; a fixed status footer reports
   placement errors and whether the new layout is clear.
   Inspection works even when Apply is disabled. Cancel removes all markers and restores the
   previous camera. Water-level terrain conflicts still require adjusting placement,
   instrument clearance or size; visualization does not bypass safety checks.
4. Apply refits each musician cloud above its instrument and recalibrates strike
   positions. MIDI files, routing/timing offsets and figurine offsets/rotations
   remain unchanged. **Undo last arrangement** restores the last operation's
   instrument/cloud poses, cloud dimensions and launch maps, not subsequent
   unrelated MIDI or figurine edits. Undo is session-local and unavailable after
   importing a scene, removing/replacing a participating object, or changing a
   musician's launch-map reference.

Arrangement settings are saved with the conductor. Loading settings, starting
MIDI, or manually tweaking an instrument never automatically reruns arrangement.
Stop playback and wait for airborne hail before arranging; capture, flight and
offline export also block it. Arrange before **Capture take**. Ground checks use
sampled terrain and conservative object bounds; decorative foliage/effects are
not guaranteed collision-free. A failed application restores the previous
geometry/calibration rather than leaving a partially arranged ensemble.
Temporary live previews block playback, emergence, capture, flight, export and
scene settings save/import until applied or cancelled.

The conductor tab also has **Rise ensemble** and **Lower ensemble** buttons,
independent of arrangement. One click starts the existing emergence animation on
every unique assigned instrument, using its own duration, playing clearance and
submerged margin; instruments already at the requested target are skipped. No
MIDI file is required. Every instrument is checked before any starts. Horizontal
positions and the conductor cloud remain unchanged. During MIDI playback or an
unpaused take capture, musician clouds and their launch maps stay fixed, including
after rising; existing hail is not moved or retargeted. Lowering instruments can
therefore let hail fall into the water, producing splash sounds and ripples.
Without playback/capture, rising realigns and recalibrates the musician clouds
without resizing them.
Status reports whether clouds were preserved. Pause, another active emergence,
flight, rendering/replay, real-time recording and temporary previews still block
starting these group commands.

For placement, the conductor tab provides **Quick camera view**: **Front**,
**Top**, **Left side**, **Right side**, and **Isometric**. Choosing a view moves
the camera immediately; **View** reapplies the selected preset after you move the
ensemble. **Restore original view** returns to the camera pose, projection/framing
settings and mouse mode saved before the first preset selection. Switching presets
does not overwrite that original; restoring starts a new selection cycle.
The arrangement dialog's static views share the same restore point. The restore
point survives closing the dialog or selecting another cloud, but is session-local
and cleared when scene settings are replaced. No MIDI or arrangement Apply is needed.
Views are ensemble-relative and retain the current perspective projection;
Isometric uses an equal-axis viewing angle. Side views are raised if necessary
to clear water, terrain or objects. Presets/restoration stop an active auto-flight
but do not resume it. Offline rendering, paused capture and temporary arrangement
previews block these controls.

The same dialog offers **Audience / front-wide**, **Front-left/right
three-quarter**, **Over conductor's shoulder**, **Elevated overview**, and
**Selected instrument close-up**. Select an assigned instrument for the close-up,
then **Place camera at selected view**. Framing uses the current camera FOV,
viewport aspect, configurable margin and clearance, including cloud figurines.
If necessary, a shoulder view moves back/up to frame the ensemble safely.
Insufficient camera far clipping distance is reported rather than producing an
invisible shot. Camera placement stops an active auto-flight (including its owned
MIDI playback), but does not start MIDI or move instruments. These are static
views, separate from **Ensemble cinematic** flight.

##### Playing a single cloud

The **Choose MIDI...** button inside **Clouds... > MIDI - hail** opens a filesystem picker
for arbitrary local `.mid` / `.midi` scores, including files outside the Shen
project. **No matching WAV is required.** This is separate from the main panel's
older **MIDI notes + matching WAV** ocean-reactivity mode.

1. Select/enable an instance in **Instruments...** and configure its sound and volume.
2. In **Clouds...**, create/select a cloud and open **MIDI - hail**.
   Choose the desired named instance as its **Launch-map reference**, set **Placement drop clearance** and click
   **Place above instrument**. This fits the cloud unless **Keep current size**
   is set, then captures the instrument's
   layout as a cloud-relative drop pattern, also retaining world positions for
   optional aimed playback. Then **Choose MIDI...**.
   The filename, playable-note
   count and skipped-note counts are shown. Loading never enables the instrument
   or starts playback automatically.
3. Use **View launch map** to watch the performance. MIDI continues
   while its dialog is closed; **Ctrl+U** restores the main controls.
4. **Play MIDI**, **Pause/Resume** and **Stop** control only the selected cloud.
   Pause freezes its score, hail and ringing without pausing other clouds,
   manual drops or the ocean. Preview pause freezes all performers; resuming
   preview does not override an independently paused cloud.
5. Instrument **Clear all hail**, main **Stop** and WAV **Play** stop all cloud
   transports. Starting another cloud stops WAV music but preserves other clouds.
   Stop and Play MIDI restarts that cloud's piece using its selected silence options.
   Moving, disabling or replacing a receiver does not stop or retarget the cloud.

**Vertical drops are the default.** Each note selects a release point attached
to the cloud, and the stone starts from rest and falls under gravity. Moving the
cloud moves the pattern: it may hit different bars, another receiver or water.
Neither the old MIDI pitch nor the reference instrument attracts the stone.
The pattern includes small release-height offsets for raised accidental bars,
so an aligned cloud and stationary instrument can still play normal MIDI chords.

Enable **Use aimed trajectories (optional)** to restore world-targeted playback:
the planner gives stones an initial velocity toward their saved strike locations.
This can preserve the original notes after moving a cloud. It does not steer
stones once airborne, and moving/swapping receivers can still change their sound.
The option defaults **off**, including for older settings without an explicit
choice. Stop playback to change modes; scene JSON and cloud defaults retain it.
Ocean/wind settings do not currently apply wind forces to physical hail.
Older calibrations infer a pattern center from their saved points; use
**Place above instrument** once if an old pattern needs realignment.

Use **Calibrate map** while stopped to recapture the reference layout and optional
world targets without moving the cloud. **Place above instrument** moves the cloud
into positional and rotational alignment and also recalibrates. The cloud's
orientation and calibration frame are saved with scene JSON, cloud defaults and
takes. Older scenes without these fields retain their original axis-aligned
behavior; click **Place above instrument** to realign them after rotating an
instrument. First Play
calibrates automatically only if no map exists. Moving a receiver never changes
an existing pattern, including between loops or later plays. A saved pattern can play
even with its original receiver disabled. Changing the reference clears the old
map. For a water-only performance, choose **Water (flat mean-level surface)** and
**Place above water**; it preserves size and its 128-note spatial grid emits hail over the water
without requiring an instrument.

By default, **Play MIDI** adds pre-roll equal to the actual cloud flight time,
so initial notes have time to fall. **Custom silence** replaces that preparation
delay. MIDI requires a cloud; instrument buttons/clicks still provide independent
manual test drops without a cloud.

Enable **Ignore MIDI velocity** to play every MIDI note at full strike strength,
using the **Instrument volume** slider for overall loudness. This overrides both
velocity-based sample selection and per-note gain; different pitches and camera
distance can still affect perceived loudness. Uncheck it to restore the file's
note dynamics. Manual drops still respond to impact speed. The option defaults
off, can change during playback for subsequent impacts, and is remembered by
clouds' **Save as default** button. Each cloud can choose this independently.

**Loop MIDI** repeats until Stop. Without custom silence, the original MIDI
timeline (including edge rests) repeats continuously, with pre-roll only before
the first pass; hail for later passes launches across loop boundaries.

Enable **Custom silence (replace MIDI edge rests)** to set:

- **Before first note (s):** delay from Play to the first calibrated impact time.
  The file's leading rest is removed, with no extra pre-roll. For short or zero
  delays, stones start already in flight at the appropriate height and velocity;
  they still make sound only on real contact.
- **After this cloud's ringing (s):** interval after this cloud's actual collision
  sounds have finished, whether from bars, drum or water.
  File trailing rests are removed. By default, sufficiently quiet sample tails
  are faded out over 50 ms after the configured quiet hold, rather than waiting
  through the entire recording. Use **gear > MIDI > Wait for full sample
  ring-out** to preserve the original full-decay behavior. MIDI note-offs
  do not define the end of a piece; on the piano they damp the string (see
  **Note length** below). Other clouds can still be sounding; their
  voices do not delay this cloud's ending or next loop.

**Note length** (**gear > MIDI > Respect note length (piano dampers)**, on by
default): a piano string is damped, with a short 0.25 s release, once its MIDI
note has lasted its written length from the hammer strike. The sustain pedal
(controller 64) holds released notes until it is lifted, and striking a key
again replaces its earlier sound. A note with no note-off rings out. Mallet bars,
drums and water have no dampers and always ring out, as do hand-dropped hail.
Turn the option off for the previous full ring-out of every strike.

The MIDI parser stores both the key-held duration and the pedal-adjusted
sounding duration when their release events are present. The piano's dampers
use the pedal-adjusted duration; its physical key motion is unchanged.

Quiet-tail detection starts only after all this cloud's pending hail has
collided or expired. It sums conservative peak bounds from the remaining PCM
samples, including strike velocity, sample gain and transposition. A quiet
section followed by a later transient cannot prematurely end the piece.
Instrument volume/muting, camera distance and ocean/wind do not change the
decision. A lower threshold retains more of the decay; a longer hold adds
confirmation time. Neither setting truncates notes within the MIDI phrase or
changes ordinary, non-custom loops. The ending delay starts after the fade has
finished, so even a zero-delay loop does not abruptly stop an audible tail.

Instance overrides follow the **actual receiving instrument**, not the cloud's
launch-map reference. If one cloud strikes several instruments, each receiver's
peak bound is divided by its effective threshold and these contributions are
summed; the total must stay at or below 1 for the longest effective hold among
that cloud's still-playing receivers. This preserves the combined-signal
safeguard and global behavior when no overrides are enabled. Water splashes
continue to use global defaults. Changes affect subsequent boundary checks;
an already-started fade is allowed to finish.

Both delays accept 0-3600 seconds in 0.1-second steps. Interior note spacing and
tempo changes are preserved; trimming considers playable notes after drum/range
filtering. For custom loops, the quiet interval between passes is
**After ringing + Before first note**, without an extra hail preparation delay. Pause freezes
both delays, quiet holds and fades as well as falling hail and ringing. Loop/silence controls are locked
during playback; Stop to change them. **Save as default** remembers the options
across restarts without automatically starting music.

These are per-piece boundaries intended to support a future MIDI playlist:
with custom silence enabled, the scheduler's `finished` signal fires only after
ring-out and the ending quiet interval, allowing a future playlist controller to
start the next piece with its own leading delay. Stop, errors and loop iterations
do not emit that signal. Playlist selection/ordering is not implemented yet.

The parser merges Standard MIDI format **0/1** tracks, preserving tempo changes,
running status, note-on velocity and initial/trailing rests. PPQ and SMPTE timing
(including 29.97 drop frame) are supported. Format 2 independent sequences,
malformed files and files over 64 MiB report explicit errors.

All mapped note-ons release hail; General MIDI program changes,
pedals and note-offs do not change the selected timbre or truncate natural
decays. The mallet reference maps MIDI 21-108; the water reference maps 0-127.
Unmapped notes are skipped and counted, never clamped.
Channel 10 percussion is skipped by default; enable **Include percussion channel (10)**
to release hail for those events too. The actual receiver still selects the sound.
Filtering and trajectory height are locked
while playing. Receiver position, sound, volume and label visibility can still
be changed, and receivers can be swapped.

The scheduler releases real rigid bodies early, using fixed-step gravity with
no score-hail air damping. Chords fall together, including raised accidental
bars when the cloud and calibrated instrument remain aligned. Sound starts only on actual
receiver contact, not on a MIDI timer.
File velocity selects recorded dynamics/gain and scales hail mass; uniform
flight geometry keeps chord timing aligned. Another bar produces its actual pitch;
a drum produces percussion; water produces a splash; expiration produces no sound.
None of these outcomes substitutes the scheduled MIDI pitch or aborts the piece.
Moving a receiver vertically changes impact time, and moving it away can delay
completion until stones reach water or expire. Custom ending silence still waits
for all of that cloud's pending stones and actual sound tails.
Stationary calibrated timing is quantized to the physics step
(about 16.7 ms at 60 Hz), with normal audio-device buffering in addition; this
is not sample-accurate DAW synchronization.

Spent hail is removed 0.15 seconds after impact to keep longer scores
bounded. Before playback, a density
check reserves the shared 192-live-stone budget across clouds, including
overlapping loop passes, existing manual hail, and the longer fall to water
if an instrument is moved away.
If a score is too dense, lower its cloud, stop another cloud, or use
a lighter arrangement. Oversized scores are rejected explicitly,
not silently thinned.

For video, start **Real time recording** before **Play MIDI** to include the
selected lead-in and impact audio. MIDI paths, launch maps and playback choices
are stored with clouds in scene JSON and **Clouds > Save as default**. Receiver
mode, pose, sound and volume also round-trip through scene JSON; live physics events
and playback positions are not saved or resumed. Live MIDI devices, playlists
and seeking remain later work.

#### Independent cloud performers

Each cloud owns a MIDI scheduler, calibration reference, drop pattern, trajectory mode, placement clearance,
percussion filtering, looping, silence and velocity override. Multiple clouds
can play concurrently, including different MIDI files using the same launch region.
**Xylophone/Marimba** are two timbres available independently to every mallet
instance. Different instances can use different timbres simultaneously. Their
sound, volume, geometry and manual testing controls remain instrument properties.
The reference supplies calibration geometry only. The shared `Hail` runtime owns
all physical bodies; receiver colliders dispatch their actual contacts through
`receive_hail`, and each receiver selects its own sound/effect. Adding a receiver
does not require changing cloud playback. **None** leaves an uncalibrated cloud decorative.

The [instrument registry](instruments.gd) owns instance creation, persistent
identity, collection settings and deletion. The factory's `TYPES`/`TYPE_NAMES`
tables define the available types; type-specific settings validation/restoration
and controls must be extended when adding another configurable type.
New scene-level receivers can extend [impact_receiver.gd](impact_receiver.gd),
put their colliders on `HailSystem.RECEIVER_LAYER`, and set each collider's
`hail_receiver` metadata to themselves. Implement
`receive_hail(collider, stone, speed, velocity)` to play audio/apply effects and
return the actual MIDI pitch, or -1 for an unpitched response. The base provides
voice ownership, pause and cleanup across concurrent clouds. Emit `impact_played`
for the selected-instance impact display. `launch_points()`
is needed only to expose a new calibration reference; it is not consulted
during an existing performance.

The piano defers its sounding impact until a hammer physically reaches a string.
The hail collision is recorded at the key, while the MIDI scheduler tracks its
launch ID until the hammer reports the note or the action times out. This also
allows the hailstone to return to the shared pool before the action finishes.

Hail originates in the cloud volume. Default release points follow the cloud,
not the receiver or saved world targets; their initial velocity is zero.
With an aligned cloud, their vertical paths reach the front portions of the
bars, avoiding the raised accidental row. Moving the cloud changes where they
land, without recalibration or sideways compensation. Once a stone is released,
moving an object does not move or steer it. Optional aimed mode supplies an
initial sideways/downward velocity instead. Neither mode teleports airborne
stones or triggers sound on a timer. MIDI velocity still controls sample dynamics
independently of the trajectory.

Cloud altitude determines flight time. **Placement drop clearance** (0.5-80 m,
default 4 m) sets the emission clearance used by cloud placement;
changing it alone does not teleport the cloud. The helper moves the actual
cloud while preserving its size, shape and lighting.
Default drops require the calibrated pattern to fit inside the cloud; enlarge
an undersized cloud rather than compressing or aiming the pattern. Emission must
be at least 0.5 m above water, with at most 6 seconds of planned flight. Horizontal
distance from the old reference is unrestricted. Aimed mode instead requires
clearance above its saved world targets and limits sideways launch speed to
20 m/s. Lower clouds also reduce the number of stones simultaneously airborne.

Looping, pauses and custom beginning/after-ringing silence work with clouds too.
For short custom lead-ins, the initial stones are already partway along their
cloud-to-bar trajectories; choose a sufficiently long beginning delay (or turn
off custom silence) to see every initial launch leave the cloud.

Only the selected playing cloud's geometry and reference selection are locked;
you can create, configure and start another cloud while it plays. Direct source
cloud geometry changes stop that playback; receiver motion does not.
Removing a cloud clears only its hail, voices and transport.
Pausing/stopping one cloud does not affect the others, and custom ending silence
waits only for that cloud's own voices. The shared body and voice limits still apply.

Save **Clouds > Save as default** for all performers and **Instruments > Save as
default** for the complete instrument collection. Clouds and instruments have persistent
identities, so renumbering does not switch their MIDI settings. Missing score
files produce explicit warnings and never start playback.
Save both menus to preserve the same instrument associations after a restart.
Old scene/default formats are not migrated.
Real-time recording and offline takes include cloud hail, impact audio and
instrument ocean emergence. Melting remains future work.

#### Water and physical performance limits

Water is a real hail collider at the ocean's **flat mean sea level**, not the
GPU-displaced animated wave surface. A first water contact plays a sampled
stone-in-water splash and injects a ripple at that physical location.
The CC0 Nox_Sound take 02 recording is peak-normalized to **-18 dBFS**,
approximately **16 dB quieter** than the audition copy, with 20 ms of near-silent
lead-in removed. Its natural tail, velocity scaling, spatial attenuation and
water-bus limiter remain intact. Splash voices have a 240 m distance cutoff;
raising their volume does not extend that cutoff. The limiter may reduce the
boost when many splashes overlap. The build stages the prepared sample and
license from the shared [water-impact pack](../../assets/nox-sound/stone-water/README.md);
no audio tools or downloads are needed at build or playback time.
The drum sound is still synthesized locally.
Water hits automatically enable connected ripple tiles at their actual impact
positions. Distant simultaneous splashes coexist without recentering or clearing
older waves, subject to the active-tile GPU budget described above. This is not wave-following
water collision, a fluid solver or buoyancy. Hail water contacts do not create
spray particles; ocean emergence has its own decorative water droplets.

Physically shifting a receiver can change pitches or create misses without
changing MIDI or airborne stones. Because these bars use a piano-style layout
with staggered natural/accidental rows, a uniform horizontal shift is **not**
a general semitone transposition control. Reliable uniform physical transposition
would require an evenly spaced chromatic receiver. Keep the cloud aligned with
the calibrated, stationary instrument to preserve the original song's notes and timing.

### Swarm sky show

Open **Swarm...** to configure a swarm-led Rain Canopy show:

1. Enable the instruments and configure an enabled cloud conductor with Rain
   Canopy routes targeting them. Set each instrument's emergence settings and
   use **Prepare submerged** or the conductor's **Lower ensemble** to fully
   submerge it. Instruments must not overlap in a way that causes hail intended
   for one instrument to hit another.
2. Select the **Rain Canopy conductor**. Add MIDI files in playlist order, one
   absolute path per line, or use **Add MIDI files...**. The first is a short
   sacrificial intro; its early notes can fall while instruments are submerged.
3. Use **Refresh assigned instruments**, then reorder the activation and
   deactivation lists separately. Each list must contain every assigned
   instrument exactly once. Set the hover times, flash color and departure
   behavior for each direction.
4. Choose **Drones** or **Fireflies**, enter one phrase per line, position home
   and the word center, and click **Apply swarm & fireworks**, then **Start**.

The swarm flies from home toward the word center and starts the intro when it
enters **Intro cue distance**. It visits each instrument, flashes while hovering,
and triggers its rise. Once all instruments have reached their playing positions
and the intro's audible tail and configured gap have finished, the next MIDI
begins. The swarm writes the phrases while the playlist continues. After both
the writing and the playlist, including the final audible tail and gap, finish,
it visits the instruments in deactivation order, lowers them and returns home.
The show completes only when outstanding lowering movements finish.

**Sky-writing sequence repeats** is finite and applies to the phrases, not the
playlist. Home is a position and radius, not an automatically generated hut,
hive or cave.

Controls:

- **Tour instruments during the playlist** (off by default): after the intro
  and instrument activation, the camera flies climbing and diving passes along
  the longer side of each assigned instrument and circles the ensemble,
  continuing across songs rather than returning between them.
  At the end of the last song it finishes its current leg (or completes the
  orbit to avoid an abrupt turn) and returns along the safe route to the
  original camera position and view, potentially during the
  finale. The show waits for the return before finishing. Set maximum speed,
  instrument standoff, and obstacle clearance, then click **Apply swarm &
  fireworks**. The camera is locked to the tour during the show; stopping the
  show releases it at its current position. Starting is refused if the route
  cannot be cleared; try another camera position or adjust the tour settings.
  To clear obstacles, a pass may use a greater standoff or reverse its climb
  and dive.
  Clearance checks approximate instrument, cloud, terrain, and still-water
  geometry, not moving waves or every scenic object. The first playlist item is
  the activation intro; a playlist that ends before the tour begins produces a
  warning, and a short playlist may end before all passes and the orbit.
  Recorded shows re-create the tour during offline rendering so their camera and
  spatial audio move together. Pre-flight simulation is not included.
- **Fireworks finale** is off by default. New shows have three virtual
  raft/cannon pairs. Use **Spread rafts ahead** for a layout based on the
  current camera, then enable fireworks and **Apply swarm & fireworks**. Select a
  pair to edit its coordinates; **Add pair**,
  **Duplicate pair**, and **Remove pair** stage changes until **Apply swarm &
  fireworks**. One to eight pairs are supported. **Spread rafts ahead**
  stages a camera-facing layout at still-water level; **Put selected raft
  ahead** places just one. **Place cannon at raft center** immediately centers
  the selected applied cannon on its raft. Cannon coordinates are relative to
  the raft. Use the fields or **Move / rotate** to position each applied
  object. Rafts stay at their chosen height rather than following waves.
- Select the show-start, sky-writing, closing-message, deactivation or
  home-departure milestone and an optional delay for the fireworks. The
  closing-message cue fires as that message begins forming and requires a
  closing message. Configure the firing window (0.1-600
  seconds), simultaneous shells across all pairs, average volleys per second, timing
  randomness, burst height and spread, burst radius and its variation, rise
  time, seed, master sound volume, relative whistle and explosion levels,
  launch whistle pitch, explosion bass and rumble length, palette and burst shapes.
  The master scales both sounds; each relative level uses 0 for mute, 1 for
  normal, and 2 for double. Automatic headroom can reduce the mix when levels
  or overlapping volleys would otherwise clip.
  Whistle pitch is adjustable from -12 to +12 semitones (0 preserves the
  original pitch) without changing the rise time. **Test fire** uses the applied settings without
  waiting for a show or the configured cue delay; **Stop test** clears it.
  Height and radius vary uniformly by the configured fraction above or below
  their average. Spread is the maximum offset in each horizontal direction;
  the first volley fires at the start of the window. Each following interval is
  independently drawn uniformly from the average interval plus or minus the
  timing-randomness fraction (with a 0.001-second minimum). Zero randomness
  gives steady intervals; the minimum makes the average rate approximate at
  maximum randomness. No launches occur at or after the window's end. The
  number of shells varies with the seed; settings that schedule more than 1,200
  shells are rejected with an error.
  Colors and spark directions also vary with the seed. **Check camera framing**
  estimates how many planned burst centers and full bursts fit in the current
  view; it stops any running test. Falling sparks and camera movement can change
  framing. The synthesized launch whistles and explosion sounds are included
  in recordings. Simultaneous shells share a sound, and dense overlapping
  volleys are attenuated to leave fireworks-mix headroom. Bigger bursts have
  deeper, louder explosions; simultaneous bursts share the sound of the largest.
  Increase **Explosion bass / depth** for more low-frequency rumble, or
  **Explosion rumble length** for a longer tail. The show waits until the firing
  window has elapsed and the final embers and sound have finished. Long rumbles
  extend the ember fade to match. A sparse schedule can finish visibly before
  the firing window closes.
  The seed and simulated clock reproduce the same volley distribution in the
  fixed-step show renderer; captured takes also replay the recorded effect.
  Older configurations and takes retain their original count-based timing and
  sound; applying edited settings upgrades them to the firing-window scheduler.
  Placement commands do not change the scheduling version. **Apply swarm & fireworks** applies
  all staged swarm and fireworks fields. **Set all instrument times** only
  changes the rise/lower time of the conductor's instruments.
- **Word center**, maximum width/height and pitch/yaw/roll place real 3D lettering.
  Its aspect ratio is preserved inside the selected maximum dimensions.
  **Face camera now** sets the staged orientation once; the words do not follow
  later camera movement. Viewed side-on, they naturally become less readable.
- **Change color when summoning rain** (on by default): each time the swarm cues
  a playlist song, it changes color while the canopy starts to rain. For a title
  cued at the start of a song, both wait until the title is fully formed; the
  song's hail pre-roll follows. The closing message flashes once fully formed,
  without starting another song. **Closing message
  flash duration** controls its length independently (0.25-30 s); the message's
  hold time still determines how long it remains visible. The show waits for
  the flash to finish, even if the swarm has already returned home. Choose
  **Flash together** (the whole swarm pulses, alternating the two colors),
  **Twinkle individually** (members flash separately in a mix of the colors) or
  **Steady color (no flashing)**, plus the duration (0.25-30 s) and flashes per
  second (0.25-10; more than 3 can trouble light-sensitive viewers). This only
  affects shows with a conductor playlist, and overrides the instrument-visit
  color if the two overlap.
- **Save camera view** stores the current position, orientation and field of
  view; **Restore saved view** recalls it. Each successful **Start** also
  stores a separate view for **Restore pre-show view**. These views last for
  the current session and cannot be restored while a show, live recording or
  automatic flight is active. They can be restored while that show's offline
  render runs.
- **Record and render on Start** (off by default; match window at 30 fps):
  **Start** plays the show while you steer the camera. Choose **Match window**,
  a landscape/portrait/square preset, or **Custom** width and height. Match
  window uses the actual scene viewport in pixels when Start is pressed, with
  odd dimensions rounded down to even numbers; the displayed output size
  remains fixed for the recording. Existing saved shows without these settings
  retain their previous landscape resolution. Output dimensions must be even,
  within 7680 × 4320 in either orientation, and supported by the GPU.
  **Show render framing preview** displays a separate low-resolution live view
  with the chosen output aspect ratio, even when the window has a different
  shape. It stays visible when the Swarm dialog closes and is not included in
  the video; turn it off to avoid its additional GPU work. A few seconds after
  the show completes, it is rendered offline, at fixed time steps, with your
  camera moves, to an MP4 in `1.0/render` named
  `swarm-YYYYMMDD-HHMMSS.mp4` (with `-2`, `-3`... if taken). The `.json` beside
  it holds the starting scene and the camera path. A matching
  `swarm-YYYYMMDD-HHMMSS-chapters.txt` contains timestamps and titles ready to
  copy into a YouTube description. The opening begins at 0:00; later songs use
  the first observed instrument impact in the offline render, rounded down to
  the previous second. A song with no instrument impact uses its scheduled
  first note and produces a warning. A fully formed closing message is also
  included. Titles come from song-start word cues; without one, the MIDI
  filename is used. Review and edit the names before publishing.
  Markers less than 10 seconds apart are combined, with the original time in
  parentheses, so that YouTube can recognize the chapters. YouTube requires at
  least three chapters; short shows may need manual editing and produce a
  warning. The checkbox and its choices
  apply without **Apply swarm & fireworks**. A show that stops early is not
  rendered.
  - Only the camera is taken from the live run. The render starts from the scene
    and preferences as they were at **Start**, so later edits and pauses do not
    appear. MIDI, instrument and audio files are read again while rendering.
  - The camera is matched to show steps (song, instrument visit, word cue), so
    it stays in sync if a step takes slightly longer offline; it eases over
    half a second between steps.
  - The live preview's speed does not affect the video. Rendering is much slower
    than the show, especially at 4K; keep the app open until it says the MP4 is
    saved (closing it cancels the render). **Cancel export** in the main panel
    stops it.
  - The audio comes from a temporary movie in the app's user data folder that
    grows with the show's length (about 1 GB per 10 minutes). The render
    stops if it reaches 4 GB, at roughly 40 minutes of show.
- **Continue offline rendering despite missed / incorrect notes** (off by
  default, beside the recording options): lets an offline swarm-show render
  finish even if some notes expire or hit the wrong instrument. The final
  saved-movie status includes warnings with the affected song, instrument and
  impact counts; missing notes are not repaired. This checkbox applies immediately
  to the next export, without **Apply swarm & fireworks**, and is included in
  saved settings/defaults. Live shows remain strict. Missing files, invalid
  routes, encoder/disk failures and other fatal errors still stop rendering;
  this is not a guarantee against every possible failure.
- **Hold each title until its song ends** (off by default; shown with musical
  word cues): a title stays written while its song plays and disperses once the
  song finishes or fades out as quiet. **Word hold time** is then the shortest it
  stays. A later cue or the closing message still replaces it.
- A title cued at the start of the next song begins forming as soon as the
  current song's score finishes, while its notes are still ringing; the next
  song waits for both the title to form and the notes to stop. Decorative rain
  can already be visible if idle canopy rain is enabled.
- **Debounce hail (one hit per stone)** (off by default): during a show, each
  stone stops colliding right after its first hit, so it cannot bounce back onto
  a key. A stone only ever sounds one note with or without this; it changes the
  motion, not which notes play.
- **End each song when quieter than** (on, -60 dBFS by default): once every
  note of a song has struck and what is still ringing stays below this level for
  the gear settings' quiet hold, it fades out over 50 ms and the show moves on,
  without waiting for long sample tails or trailing silence in the file. The
  check continues after the score ends if any sounds are still ringing. The
  level combines all of the song's instruments, before instrument volume. Raise
  it towards -20 to move on sooner; turn it off to play each file and its tails
  completely. **Delay after audible song tail** starts after this.
- **Show word box** outlines the word area without running a show, with a faint
  **Preview** of one title or the closing message at its real size.
  **Move / rotate / resize...** (or clicking inside the box while **Move /
  rotate...** is open) edits it directly: move and rotate it like other objects,
  drag the white edge squares or type its width and height, or use **Face
  camera**. Changes apply when the mouse is released, without **Apply
  configuration**, and reset a running swarm as Apply does. Editing is locked
  during a show, and the box never appears in previews, takes or recordings.
  Use **Save as default** to keep the result.
- **Home X/Y/Z**, home radius and cloud width/height/depth determine the flight
  region. Cloud dimensions describe a soft ellipsoidal envelope, not a box.
  **Home at camera** copies the current camera location into the form.
  Place the region and routes clear of terrain, water and buildings.
- Launch, formation/disperse and return times are **minimums**; travel grows
  as necessary to respect maximum travel speed. Hold and wandering intervals
  are configurable separately.
- For activation and deactivation independently, choose to wait until the
  instrument reaches its target or depart after the specified delay. A delayed
  departure can leave movement in progress while the swarm visits another
  instrument. The swarm remains a moving 3D cloud in flight and during visits;
  its height above an instrument includes clearance for the cloud's height.
  Interruptions and missing instruments are reported in the panel.
- **Delay after audible song tail** is measured after the conductor finishes
  and its instrument sounds stop ringing, including after the final song.
  Later songs start only after all instruments have risen. Physical missed or
  wrong-instrument impacts during a later song stop the show with an error
  identifying each affected instrument, impact counts and the first wrong
  pitch or receiver. The error is also printed to the Godot log; skipped-route
  warnings are separate from physical impact failures.
- **Hold / Resume** pause/continue the swarm, conductor and show-triggered
  instrument movements; hail already in flight continues moving. **Sky-writing
  preview (%)** previews the lettering, not the full show. **Disperse** and
  **Return home** interrupt the show. **Hide** stops and hides it. On
  interruption, existing instrument movements continue; reset/submerge the
  instruments before starting another show.
- Member count (32-1000), scale, two glow colors, brightness and variation seed
  control appearance. Drones use procedural quadcopter geometry and steady
  lights; fireflies use small bodies, blinking soft sprites and subtle held-word
  drift. Both reuse the same choreography.
- **Firefly flash rate (/s; 0 = steady)** controls blinking. The default **0.35**
  gives roughly one flash every three seconds per firefly, with different
  individual rates and irregular gaps, flash lengths and peak brightness.
  Flashes rise quickly and fade softly; a faint residual glow keeps lettering
  readable. Increase the rate for a busier sparkle, reduce it for quieter
  blinking, or choose **0** for steady lights. Drones always stay steadily lit.
  Like other panel edits, apply the configuration to use the new value.
The playlist uses the conductor's physical hail playback, not direct MIDI
audio. Flight time and MIDI leading silence can delay the first audible note.
Conductor routes may intentionally filter channels or tracks and may skip
notes outside an instrument's range. Routes with no playable notes are skipped
with a warning; the remaining instruments continue. Warnings stay visible in
the show status, and a song with no playable routes stops with an error.
Starting a playlist item stops main WAV playback, as when playing the conductor
manually. Scene and swarm defaults save stable conductor/instrument identities
and absolute playlist paths; keep the referenced files available.

The original built-in **5x7 dot lettering** supports uppercase A-Z, digits,
spaces and `- . ! ? : '`. Typed lowercase is converted to uppercase. There can
be 1-100 phrases, each up to 32 characters. Unsupported characters, blank phrases,
or too few members to cover a phrase's lit cells report an error and preserve
the applied show. Additional members subdivide the lettering cells rather than
all occupying the same point. More members and smaller glow sprites help when
you want to distinguish individual flyers instead of clusters of light.

Configuration edits are staged: **Apply swarm & fireworks** validates and replaces
the show, resets its playhead and holds it. Transport and the preview slider
operate on the **applied** show. Apply before saving defaults. Main
**Save as default** includes the swarm in the complete scene; the panel's save
button saves only its applied show. Scene imports and startup defaults restore
the exact seeded composition and playhead but leave transport held, even if it
was running when saved. Earlier compatible scenes without swarm data load with
it off. Main preview pause freezes it and disables edits.

Takes capture configuration, show phases, transport changes and interrupted-flight anchors.
Positions, profile variation and blinking derive from the saved seed and
playhead, so backward seeking and offline MP4 rendering do not depend on frame
rate or a physics simulation. Recorded audio includes the canopy's instrument sounds.
Motion is versioned so older recorded takes retain their original choreography
and timing. Ordinary older scene/default settings adopt the cloud motion when
loaded; applying a configuration also upgrades an explicitly legacy show.
Blinking likewise uses the saved seed and playhead rather than real-time random
numbers. Old takes preserve their previous glow pulsing, while old scene/default
settings adopt the new blinking. The flash rate is saved with scene/menu defaults
and recorded parameter changes.

Rendering uses two GPU-instanced batches (bodies and emissive sprites), with no
per-member physics bodies, shadows or lights. Glowing flyers do **not** illuminate
the ocean or scenery. Begin with 500 members and profile your scene; model detail,
transparent overdraw and CPU trajectory/target assignment affect performance.
This is decorative choreography, not collision-free flight planning, obstacle
avoidance or a biological flock simulation.

Visual behavior is separated into [swarm_profiles.gd](swarm_profiles.gd), while
[swarm.gd](swarm.gd) owns placement, lettering and transport. To add a future
profile, supply its mesh factory, name, blink and held-drift settings in the
profile module; choreography does not need replacing. Animated birds/bats and
arbitrary imported skeletal models need an additional animation adapter and are
not included yet. All current geometry, lettering and glow effects are generated
in source; there are no new downloaded assets or asset-license dependencies.

### Windmill and bellows prototype

The windmill is initially off. Show the island, open **Windmill...**, choose
**Place / move on beach...**, and left-click dry, fairly level ground. Esc
cancels. Use the panel to adjust position and heading, or remove the prototype.
The main **Save as default** and scene JSON retain its state.

**Size multiplier (visual only)** ranges from 0.5x to 4x; 1x is the original
size and 2x-3x helps the windmill match larger instruments. It uniformly scales
the tower, sails, bellows, reservoir and manifold around the placement origin,
keeping the foundation's bottom at that origin. Move/rotate picking and bounds
follow the resized geometry. Flexible hoses reconnect to the scaled manifold
outlets while retaining their world-space thickness and instrument endpoints.
Size does not change sail speed, pumping, reservoir capacity, leaks or air demand.
Scenes and recorded takes retain the multiplier; replay restores size changes at
their recorded frame times, including backward seeking. Older files default to 1x.
Like the other windmill controls, resizing is locked during preview pause and
offline replay/rendering.

The existing weather wind turns the sails and drives a crank and bellows. Sail
speed is proportional to wind strength, and pumping is proportional to sail
speed. Reservoir pressure rises while supply exceeds the combined demand of
all enabled saxophones, the small leak, and the **Test air valve**. A full
reservoir stays at 100%; pressure cannot fall below zero.

To test stored air, let pressure build with the test valve closed. Engage
**Master lever: lock sails (stop pumping)**, then drop hail on a saxophone or
play C4 MIDI through it. The visible lever changes position, the sails and
bellows stop, and stored pressure falls as the saxophone plays even though
weather wind continues. Unlock the lever to resume pumping. The panel reports
sail speed, pump rate, instrument demand and reservoir pressure. Several
saxophones share the same supply, so simultaneous notes drain it faster.

Air flows from the reservoir into a distribution manifold on wooden stands,
then through a separate leather hose to each enabled saxophone. Use
**Manifold outlets (checked = open)** to isolate one instrument without changing
the others. Each visible wooden valve handle aligns with its outlet when open
and turns across it when closed. To test isolation, add two saxophones, charge
the reservoir, lock the sails, close one outlet, and drop hail on each instrument.
Only the open outlet supplies sound and consumes air. The manifold uses the same
shared reservoir pressure; separate hose pressures are not simulated.

The multiplier represents local wind exposure; it does not change the weather
itself. Pressure and motion pause with the preview and are captured in
performance takes, including outlet changes and backward seeking. Outlet editing
is locked during preview pause and offline replay/rendering. Older windmill
settings default to unlocked sails and open outlets. This is
a simplified visual and airflow model, not a physical pressure/acoustic
simulation; the test valve itself produces no sound. Wind direction does not
yet affect the sails.

### Beach bonfire

Open **Bonfire...**, choose **Place / move on beach...**, then left-click dry,
fairly level island ground. The island must be visible. **Esc** cancels placement;
right-mouse camera flight remains available. Invalid placements report an error
and leave the existing fire unchanged. There is one reusable bonfire, initially
off. **Remove** hides it and stops its sound; placing it again enables it.

Use the panel to adjust:

- Position X/Y/Z and rotation. **Snap to ground** resnaps the current horizontal
  position to the generated terrain. Click placement rejects underwater ground
  and steep slopes; manual coordinates remain available for artistic placement.
- Overall scale and flame height, flicker, ember amount and smoke amount.
- Weather-wind influence and variation seed.
- Fire/light color, light brightness and finite light range.
- Optional firelight shadows and spatial crackle audio, with independent volume.

The logs use textured wood with procedural end grain, charring and glowing cracks.
Animated flame billboards, rising embers and smoke run as GPU-instanced effects.
One flickering local light illuminates nearby scenery and the ocean's wave
highlights. Shadows affect opaque scenery; the ocean retains its existing
shadow-disabled water material. This does **not** add recognizable flame-image
reflections, physically simulated combustion, fluid smoke or indirect/global
illumination. Wind response is an artistic approximation.

The optional looping crackle is synthesized originally in source, not a downloaded
recording. It is positional and distance-attenuated. Preview pause freezes the
visual fire; its audio also pauses unless disabled in **Settings > Pause**.
Turn sound off in the panel to silence it.

The main **Save as default** includes the fire in the complete startup scene.
The panel's **Save as default** saves only the bonfire. Scene JSON includes it
too; earlier compatible scenes without bonfire data load with the fire off.
Performance takes capture fire configuration changes and an explicit animation
clock, allowing repeatable visual seeking and offline MP4 rendering. Crackle is
captured through the normal Master audio recording, including camera attenuation;
offline replay uses that recording rather than synthesizing duplicate sound.
Editing is disabled during preview pause and offline replay/rendering.

For lower rendering cost, disable shadows or reduce smoke/embers. Large flames
and smoke increase transparent overdraw. A controlled 1440x900 Intel GPU fixture
measured about 1 ms additional GPU time with a shadowed fire; this is not a
frame-rate guarantee for other hardware or scenes.

The build reuses the existing **ambientCG Wood066, CC0 1.0** maps and stages their
license with the bonfire textures. See the shared
[hut material provenance](../../assets/shen/huts/README.md) and
[CC0 license](../../assets/shen/huts/textures/wood/LICENSE-CC0.txt).
Geometry, effects and crackle are generated in source; no new asset download is
required.

### Tiki torches

Open **Torches...** to add up to **16 independent torches**, initially none.
Each has a textured bamboo-style pole, bound fuel basket, animated flame, warm
flickering point light, sparse embers and smoke, and optional spatial crackle.
The existing single beach bonfire remains separate and unchanged.

- **Add on land...:** close the panel, then left-click visible, dry, fairly level
  island terrain. The base snaps to the actual ground.
- **Add on water...:** left-click the water within 1.5 km. The base snaps to the
  mean water level, including when the island is hidden. Dry island ground is
  rejected in water mode. Aim downward rather than at the horizon.
- **Esc** cancels placement; right-mouse camera flight still works.
- Choose a torch in the list to adjust it. **Duplicate and place...** copies its
  appearance but gives the copy a new identity and independent variation seed.
  Choose **Placement surface**, then **Move selected...** or **Snap to surface**
  to relocate/resnap it; changing the surface choice alone does not move it.
- **Surface to flame** sets the basket height above the base. **Pole below base**
  extends the pole into soil or underwater; it does not search for the seabed.
  Water-mounted torches are fixed upright pilings, not floating/bobbing objects.
  They do not follow individual waves or automatically resnap if sea level changes.
  Increase height for rough seas. Manual **Base X/Y/Z** remains available.
- Flame height, brightness, range, flicker, color, embers, smoke, wind response,
  shadows and sound are independent per torch. **Torch enabled** hides one
  without deleting it; **Remove** deletes only the selected instance.

For a nighttime xylophone arrangement, start with **six water-mounted torches**,
three along each long side, outside the playing bars and falling-hail paths.
Use approximately **2.2 m** surface-to-flame height, **2.5** brightness and
**9 m** light range (the defaults), then tune spacing/range for your instrument.
No torches are automatically added or attached to the instrument; moving the
instrument does not move its surrounding torches.

Every newly created or duplicated torch receives a distinct, saved seed, also
avoiding the current bonfire seed. Torch seeds vary flicker frequencies and
phases as well as particle patterns and animation offsets; torches do not pulse
in unison with each other or the bonfire. Imported torch arrays reject duplicate
seeds. Animation uses explicit clocks rather than frame-dependent random calls,
so saved performance seeks and offline renders reproduce the same variation.

Lights illuminate the xylophone, opaque scenery and ocean wave highlights.
As with the bonfire, this is not recognizable flame-image reflection, indirect
illumination, combustion simulation or buoyancy. There is no collision or
obstacle avoidance; poles do not block falling hail.
Shadows and sound default **off**. Keep light ranges modest and enable shadows
selectively: many overlapping local lights, flames and smoke increase GPU cost.

The panel's **Save as default** retains the entire torch collection; the main
**Save as default** includes it in the full startup scene. Scene JSON stores all
instances and seeds. Older compatible scenes without torches load with none.
Performance takes capture additions, removals and edits with per-instance
clocks. Preview pause freezes the visual effects; editing is unavailable during
pause or offline replay/rendering. Optional crackle follows the bonfire's audio
pause and recording behavior. The bamboo appearance reuses the bonfire's **ambientCG
Wood066 (CC0)** texture; basket geometry and bamboo joints are procedural.

### Beach signs

**Signs...** adds up to eight customer signs, for example for a birthday video:

- **Framed board**: a gold-trimmed board showing a photo, with an optional caption.
- **Post sign**: a wooden plank sign on a post showing a message, a picture, or both.

Choose **Add framed board...** or **Add post sign...**, then left-click dry, fairly
level beach ground. The sign initially faces the camera. Type the message (up to
200 characters) and use **Choose photo...** for a PNG, JPEG or WebP picture. **Turn
photo 90°** fixes sideways phone photos. **Move on beach...**, **Face camera** and
**Move / rotate...** adjust the placement; **Sign scale** and **Photo / text
brightness** adjust its appearance, which is useful for night scenes.

Pictures are copied (at most 1024 pixels on the long side) into `user://signs/`,
and saved settings refer to those copies. Exported settings do not contain the
pictures, so another computer needs the photos chosen again. The copies are not
deleted when a sign is removed; delete that folder's files to discard customer
photos. Signs are saved with the scene and appear in offline renders.

### Procedural island

An island appears in front of the starting camera. Use **Show island** to hide or
show it. Change the **Seed**, approximate **Radius**, or **Height** scale, then click
**Generate**; the same values produce the same island. **Random island** chooses a new seed
and generates it. Fly the camera closer to explore.

Open **Details...** for:

- **Mesh resolution:** 128 through 8192 cells per side, in powers of two. Higher
  resolutions reveal smaller terrain features but use substantially more time and
  memory. Before shoreline smoothing was added, 8192 on the development machine
  generated 134 million triangles, took about 57 seconds to generate, reached about
  11 GiB of Godot-tracked peak memory,
  and previewed at about 6 fps at 1152×648. Use 8192 primarily for offline work;
  start with 1024 or 2048 for an interactive preview. Actual results vary by machine
  and scene, and offline rendering runs in a separate process with additional memory.
  Beach smoothing requires additional generation time and temporary memory (about
  256 MiB at 8192).
- **Width and length scale:** stretch the island independently along each axis.
  **Coastline** controls shoreline irregularity; **Roughness** changes broad
  height variation; **Terrain detail** adds smaller elevation features.
- **Ridges** (0-1, default 0.65) cuts connected, domain-warped valleys into the
  inland mountain, leaving irregular crests and saddles instead of just a radial
  peak. **Erosion** (0-1, default 0.45) adds three simplified stream-power passes:
  rainfall follows the steepest downhill routes, accumulated drainage deepens
  gullies, and limited downhill soil relaxation softens steep slopes.
  These change actual geometry and the silhouette, not just surface shading.
  They apply with **Generate island**. Higher values produce more deeply cut,
  generally lower mountains; Height remains an approximate envelope, not a
  guaranteed summit elevation.
  Low terrain up to `max(3 m, Beach height + 2 m)` above sea level is protected,
  with a smooth transition inland, so beaches and the shoreline retain their
  shapes. Inland asset placement and terrain-following flight adapt to the new
  height map. Both controls at 0 reproduce the previous terrain exactly.
  Older settings/takes missing these fields use 0, rather than silently changing
  their islands. New settings and offline takes save both strengths.
  This is a deterministic terrain approximation, not a full hydraulic simulation:
  it does not simulate rivers, water flow over time, sediment transport to sea,
  overhangs or caves.
- **Beach width** creates a flatter sandy shoreline, approximately 0–30 metres
  deep. Set it to 0 for the original terrain. Wider beaches provide more room
  for assets; huts prefer suitable sites on the beach. The actual width varies
  with island shape, terrain detail and mesh resolution, and is limited on small
  islands to preserve their interior. Shoreline terrain is smoothed near the water
  before the beach is shaped; the zero-width setting disables the beach shelf.
  Click **Generate island** to apply it.
- **Height above sea** sets the beach's approximate elevation above the calm,
  mean water level, from 0.1 to 5 metres. The default is 0.3 m; the beach
  slopes gently and meets the water at the shoreline. Waves can cover it.
  Adjust this value and click **Generate island** to apply it.
- **Surface detail** adds procedural color variation. The sand, vegetation, and
  rock colors can be edited independently. These appearance changes update
  immediately; mesh and shape changes apply when you click **Generate island**
  or the main **Generate** button. Changes affect the preview.
- **Use ambientCG beach sand** replaces the sand color with Ground054's color,
  OpenGL normal, roughness and ambient occlusion maps. It is off by default and
  applies immediately without regenerating the island. The texture tiles every
  3.5 island-local metres, blends into vegetation and rock, and retains wet-sand
  darkening. The Sand color picker is used when this option is off. Geometry and
  asset placement are unchanged. The option is saved in settings and offline
  takes; older files use the original untextured sand. Appearance is captured
  when an offline take starts, so later edits do not change that take.
  The CC0 sand and rock downloads and their provenance are in
  [the material inventory](../../assets/ambientcg/README.md).
- **Populate island with assets** adds stylized palms, ground foliage, rocks and
  huts. Adjust the **Palms**, **Plants**, and **Huts** percentages independently
  from 0 to 200, then generate the island. Plants also controls rocks. Population
  scales with island area and is capped at 500 palms, 800 foliage objects, 160
  rocks and 30 huts. Placement is deterministic for the same seed and settings.
  Objects avoid water and steep ground; huts also need sufficiently level space,
  so actual counts can be lower on small or steep islands. Disable population
  and generate to remove untouched generated objects. Individually edited and
  manually created objects remain independent; remove those in **Scenery...**.
- **Choose assets & materials...** opens an on-demand thumbnail gallery. Switch
  between **Huts**, **Palms**, **Plants** and **Rocks**, then click a model.
  Cards identify the source pack; hover for details. Close with **Done**, then
  click **Generate island** to apply your choices. Each category is independent.
  The gallery includes all five complete huts (three Pirate Kit huts and Shen's
  detailed beach cabin and palapa), three palms, six ground vines and five rocks.
  The Medieval Village subset contains modular building parts, not assembled huts.
  **Original mix** retains the previous random variants and is the default.
  Specific choices are saved in settings and offline takes after generation;
  older population settings without model choices use the original mixes.
  Thumbnails render on demand and are cached for the current session.
  Shen huts have approximately 50,000 triangles each: keep Huts density modest
  for recording. They require level ground under their decks and steps; increase
  Beach width if too few fit. Population does not resize or flatten the terrain
  to force a requested number of huts.
- The same gallery has two terrain-material categories: **Mountains & cliffs**
  offers ambientCG **Rock030** cliff rock, and **Inland slopes** offers
  **Ground037** grass/moss/soil. Their PBR sphere previews use the island shader.
  Click a material, close with **Done**, then **Generate island** to apply.
  Materials blend into the existing slope/height terrain zones, using triplanar
  color, normal, roughness and ambient occlusion mapping to avoid stretching on
  steep faces. Mipmaps reduce distant shimmer; broad color variation softens
  repetition. They do not change the mesh, silhouette, shoreline, placed object
  materials or population. **Original color** restores each zone's existing
  color-picker shading and is the default, including for old settings/takes.
  Choices work independently of population and beach sand, and are saved in
  settings and offline takes after generation. Active textures replace the
  Grass/Rock picker colors; switch to Original color to use those pickers.

### Independent scenery objects

Open **Scenery...** to select any existing hut, palm, plant or rock. The current
population becomes independent objects in place: the same models retain their
positions, headings, model tilts and sizes, with no second copy left in the terrain.
They are also selectable by geometry or dropdown in **Move / rotate...**.

- Choose **New object model**, then **Add on land...** or **Add on water...** and
  left-click the desired surface within 1.5 km. **Esc** cancels, and right mouse
  still flies the camera. All catalog huts, palms, vines and rocks are available.
- **Duplicate and place...** copies the selected object's model, orientation,
  scale and height offset with a new identity. Up to 256 additional objects can
  be created, independently of the procedural population limits.
- Use **Placement surface**, then **Place selected...** or **Snap / change
  surface** to relocate an existing object or change its surface. Merely changing
  the dropdown does not move it. Ground placement needs visible dry terrain;
  huts additionally need level ground across their footprint.
- **Height offset from surface** raises or submerges the model relative to its
  normal ground/water anchor. **Model scale** resizes only that object. Water
  placement is stationary at mean water level, not buoyancy or wave bobbing;
  these decorative objects do not gain physical collisions or block hail.
- Moving, rotating, renaming or resizing a generated object pins its identity and
  exact placement. Subsequent island regeneration, seed/asset/density changes or
  disabling population leave those edits intact. Untouched generated objects
  continue to follow procedural settings. **Remove** remembers deleted generated
  identities so they do not reappear after regeneration. Hidden island terrain
  does not hide independent objects.
- **Save as default** in Scenery stores these edits and deletions for the next
  launch; the main Save as default also includes them in the complete scene.
  Export/import scene JSON and offline takes preserve them as well. Older scenes
  without object edits reproduce their original deterministic population.
  Scenery editing is locked during pause, ensemble preview, recording, take
  capture, replay, offline rendering and automatic camera flight.

The shoreline uses a terrain height map to reduce wave displacement in shallow
water, hide water below the ground, add foam, and darken wet sand. These are
visual approximations; waves do not yet refract or wrap around the island.
The camera does not collide with the island or its objects. Placement is a
visual approximation and does not flatten the terrain; large waves can wash
over beach objects. More objects can reduce preview and recording performance.
High resolutions can stall the preview while generating. The generator and
controls live in the application, not the original ocean checkout.
Ridge/erosion calculations use a fixed 129 x 129 control field and are
interpolated onto the chosen mesh. This bounds drainage-simulation work and
avoids allocating another full-size terrain grid at high resolutions; applying
the field still takes time proportional to the vertex count. Increasing mesh
resolution does not add finer erosion channels. Set both strengths to 0 to skip
this work entirely. Changing the seed changes both the ridges and drainage.
Population settings are saved with settings and offline takes; older files
without them retain an unpopulated island. Beach width and height are also saved;
older files retain their previous width and height defaults. Existing settings and
takes with beaches may produce a different shoreline and object placement after
the smoothing update. Island regeneration is disabled while an offline take is
being captured.

### Automatic island flight

Choose **Cinematic sequence**, **Coastal flyby**, **Low beach pass**, **Island orbit**,
or **Overhead reveal**, then click **Fly**. The sequence combines several viewpoints.
Flights start from the current camera position and finish automatically after one
pass; **Stop flight** ends one early. In **Flight settings...**, set the base duration
(10–600 seconds), speed multiplier (0.25–3), and minimum clearance (2–40 world
units). Actual duration is the base duration divided by the speed multiplier.

By default, the path follows the generated coastline and samples the height map.
For a smoother, more distant shot, enable **Smooth dome flight** in **Flight
settings...**. It follows an elliptical dome enclosing the island rather than
tracking the shoreline or individual terrain features. The presets still choose
different heights and views; the beach pass will not be as close in dome mode.
If the camera starts inside the dome, it rises vertically before beginning the
orbit. For the smoothest entry, position the camera outside the island first.

Clearance is an approximation, not collision detection, and does not account for
moving waves. Start with the camera above terrain and water; neither mode can
guarantee a safe escape from inside the island. Terrain-following flights read the
height map; at 8192 cells per side this may briefly stall the preview and use about
256 MiB of additional image memory. Dome flights do not need that readback.

Use W/A/S/D, Q/E, or right-click the scene to take manual control. Pausing the
preview pauses the flight; resuming continues it. Hiding or regenerating the island,
or importing settings, stops the flight. Flight configuration is saved in settings,
but importing settings never starts a flight.

### Ensemble cinematic flight

Choose **Ensemble cinematic** in the flight preset list, then **Flight settings... >
Ensemble cinematic settings...**. This preset uses the selected conductor's
participating instruments and conductor cloud, not the island's center. It combines
an opening reveal, close flybys and hovering views of each instrument, a complete
wide orbit of the cluster, and a closing pullback.

1. Configure a conductor and its musician routes. Enable the instruments, finish
   raising them, and fit/calibrate their musician clouds.
2. Select the conductor in ensemble settings and use **Choose MIDI...** to set
   its score. This disables conductor looping for one complete score pass.
   Configure the MIDI before capturing a take.
3. Set **Flight duration (% of MIDI)**, **Maximum camera speed**, and the minimum
   clearance in the main flight settings. The island flight's base duration,
   speed multiplier and smooth-dome switch do not apply to this preset.
4. Choose **Auto**, **Current camera**, or **Custom position and view** independently
   for the start and end. Custom positions use world coordinates; custom viewing
   rotations use X/Y/Z Euler angles in degrees. Auto chooses wide opening and closing
   viewpoints. Current camera uses its position and view when preparing the flight.
5. Click **Prepare flight / review summary...** (or **Fly**). Review the timing and
   selected instruments, then click **Start flight**. While preparing, the button
   shows **Preparing flight...** and is disabled. Progress and validation errors
   appear inside the ensemble settings window, even if it covers the main status.
   Starting moves the camera to
   the approved opening viewpoint. If a position violates clearance or the path
   would exceed its camera speed/turn limit, starting is blocked. **Apply recommendation**
   updates the proposed endpoint modes and/or duration and shows a new summary
   for approval. **Cancel** leaves the flight and conductor stopped.

**100%** means the camera flight lasts exactly the MIDI's duration, from MIDI score
time zero to the end of the file. **120%** adds 10% of that duration before score
time zero and 10% after it. Leading silence in the MIDI remains part of the score.
The score always plays at its original tempo; negative/positive musician timing
offsets still advance/delay their impacts.

The conductor starts early enough to prepare airborne hail for the first notes.
If the requested camera lead-in is shorter than that preparation, the camera holds
at the opening viewpoint for the separately reported preparation time before the
flight begins. This does not change the requested flight duration. Instrument
ringing may continue after the flight finishes; deterministic export retains it
with the camera held at the final viewpoint.

The path and score share simulation time. Under a heavy preview, both may run
slower than wall time; **Render conductor score deterministically** restores their
normal timing. To export, configure the flight and score, start a **new Capture
take**, approve/start the flight, and stop capture after the flight has finished.
Use exactly one enabled conductor for deterministic export. The ensemble camera is
sampled on physics ticks, so preview frame drops do not remove its path samples.

Pause holds both flight and score; manual camera takeover or **Stop flight** cancels
the flight and its score. Instrument/cloud configuration changes and island changes
stop an active flight. Importing settings restores configuration without starting it.
Routes with missing, busy, submerged or unplayable instruments are rejected.
Very short scores or widely separated instruments may require a longer flight,
Auto endpoints, a higher maximum speed, or a more compact cluster.
Duration percentages above 1000% are supported when needed; recommendations do
not truncate the score or silently exceed the camera limits to fit a short song.

Clearance uses conservative bounds for enabled instrument geometry and cloud volumes,
plus sampled terrain and water height. It does not guarantee clearance from foliage,
other decorative effects, moving waves or later scene edits. Scene configuration
must remain unchanged during the flight.

### Epic ensemble flight

Choose **Epic ensemble** in the flight preset list. The camera selects the
closest enabled ensemble by horizontal distance from the current camera to its
nearest instrument. It starts low over open water, accelerates toward the
ensemble as the instruments rise, sweeps the long axis of each instrument and
hovers at the end of each pass, then climbs and dives into a conductor hero shot.
After returning to film the lowering, it climbs away facing the ensemble.
The hero shot aims 2 m above the top of the conductor cloud, or at the center
of its visible figurine if that is higher.

1. Load the conductor's MIDI and enable **Loop**. Set the instruments at their
   desired playing height and stop any existing playback. **Fly** refreshes stale
   musician launch maps without moving or resizing their clouds. For an already
   submerged instrument, it uses the saved raised height.
2. In **Flight settings… → Epic ensemble settings…**, adjust the duration
   (default **60 seconds**), approach distance, skim height, close-pass standoff,
   climb height, hovers, and rise/lower duration. The main flight clearance
   still applies to terrain, instruments, and clouds. Settings export/import
   retains these choices.
3. For a video, leave only the target conductor enabled and start **Capture
   take** before clicking **Fly**. The flight starts the existing looping score
   and submerges the instruments without moving the clouds. Hail keeps falling
   throughout: first into water, then onto the rising instruments, and back
   into water as they disappear. The score keeps looping after the pullaway.
4. Click **Stop take** after the flight completes, then stop the conductor.
   Leave **Render conductor score deterministically** checked to regenerate
   the hail, splashes, music, and camera motion at fixed speed.

The opening skims above mean water level, not underwater. Like the conductor's
**Lower ensemble** control, instrument submersion is scripted and does not
stop at the seabed. Camera terrain clearance still applies. Turn off
**Submerge, raise and lower instruments** to fly over the surfaced ensemble.
Between shots, the camera starts climbing before rising terrain and eases back
down after it. For blocked legs, it tries a curved detour to either side of
known instrument, cloud and figurine bounds before trying to climb over them.
The final path is checked again for clearance; it is not a general-purpose
route finder for foliage or other scenery.
If no route clears the scenery, use the reported obstacle and shot to choose
what to adjust. Approach distance affects the opening, not the close passes.
To inspect a blocked route, enable **Ignore camera obstructions (diagnostic)**
in **Epic ensemble settings…**, then click **Fly**. The camera follows the
direct route without lifting over or routing around obstructions. It can pass
through geometry, and the flight status reports the first clearance problem
on that route. MIDI and instrument choreography are unchanged. Turn the option
off to resume normal clearance checks; it is not saved with the scene.
Large
ensembles or long hovers may need a longer flight. Stopping a flight early
stops its score; instruments already in motion finish their current movement.

### Saving settings

Use **Export settings** to save a JSON file and **Import settings** to restore it.
The file includes the prototype's music, volume and lighting controls, selected
MIDI/WAV paths, island parameters and visibility, advanced ocean and cascade settings,
and camera position, orientation, field of view and movement speed. It does not
contain the music files themselves.
Paths must exist on the machine importing the file; importing an invalid file or
missing MIDI/WAV leaves the current settings unchanged and reports an error.
The JSON contains those local paths, so review it before sharing.
Import stops music; press **Play** to restart. Settings are not loaded automatically
on startup. When exporting during playback, wave displacement and foam are saved
as their baseline settings, not as the momentary music-driven values.
Only generated island mesh and terrain values are saved; click **Generate** before
exporting those edits. Appearance changes are saved immediately.
Older settings files still import; version 1 files without island settings hide it,
and older island settings use the original shape and appearance defaults.

Camera: hold right mouse button to look, W/A/S/D to move, Q/E up/down,
Shift to speed up, mouse wheel over the scene to change speed, or set
**Manual speed** in **Flight settings...**. **Ctrl+U** hides or shows the
prototype panel; **Ctrl+H** opens the native **Ocean...** settings dialog.
**Ctrl+F** toggles fullscreen.

The default window is 1440×900, subject to the available display size. A
different size requested at launch is kept, for example a vertical window with
`GODOT_DISPLAY_DRIVER=x11 sh build_support/godot.sh --path "$PWD/build/waves1" --resolution 1080x1920`.
**Ctrl++** (or **Ctrl+=**) enlarges the window and **Ctrl+-** shrinks it in
steps; the normal window-frame resize controls also work. On X11, leave fullscreen
or maximized mode before using the shortcuts. Godot 4.3 cannot programmatically
resize native Wayland windows, so there these shortcuts instead enlarge or shrink
the application UI. On Wayland, drag the window borders to resize the window, or
launch with `GODOT_DISPLAY_DRIVER=x11 make run` for keyboard window resizing.

Use **Pause** beside Play, or press **Ctrl+P**, to pause the scene, MIDI hail
and camera flight; click **Resume** or press **Ctrl+P** again to continue. The
3D preview stops drawing and its frame rate is limited to 15 fps. An individually
paused cloud remains paused after the global resume.

By default this also pauses WAV, ocean/wind and fire audio, active recordings,
take capture and offline exports. **Settings > Pause** can exclude each of
those three groups. Paused recording and take capture omit the paused interval;
if capture is excluded, it continues recording the paused scene and any audio
that remains enabled. Export pause takes effect at the next worker checkpoint;
FFmpeg may finish processing already submitted data, but the result is not
published until resume. Cancellation remains available while paused.

Pause is temporarily unavailable while a real-time recording is preparing or
finalizing. Resume before starting a recording or capturing a new take.

### Recording and rendering an MP4

Install host FFmpeg and ffprobe with the `libx264` and AAC encoders (`ffmpeg` on Debian/Ubuntu).
When running in Flatpak, the app invokes host FFmpeg through `flatpak-spawn --host`.
The selected destination must be writable and have room for the finished MP4;
Godot's user-data directory also needs space for temporary video and uncompressed audio.

Choose **Real time** to record as you perform. Click **Start recording**, choose an
`.mp4` filename, then play music and move the
camera as desired. Click **Stop recording** and wait for the **Saved** status before
opening the file or starting another recording. Closing the app during recording
stops and finalizes it; this can take some time. The output is 1280×720 H.264 video
at 30 fps with AAC audio. It contains the mixed music and ocean sounds at their
current volume settings, including mute. Neither control overlay is recorded, even
when visible. MIDI drives animation; its accompanying WAV supplies the audio.

Capture and encoding run in real time, so slow hardware can produce repeated frames
and visible stutter. The status reports how many frames were repeated; on the
development machine more than half were repeated in a short test. For a smoother
result, lower **Wave map / FFT resolution** or **Wave mesh quality** under
**Ocean... > Quality** and click **Apply before recording**. Close other
GPU-intensive applications. During recording
the on-screen scene preview uses the 720p recording viewport, then returns to its
normal resolution. The final file is created only after successful encoding; an
existing destination is replaced only when finalization succeeds. Errors are shown
in the recording status. Audio and visuals can have some playback/capture latency.

For smoother results, choose **Offline**:

1. Set up the scene, camera, music, and volume controls. Click **Capture take** and
   choose a `.json` filename. Capture starts immediately, even in the middle of
   live MIDI/hail playback. Resume the preview first if it is paused.
2. Press **Play** when desired and move the camera normally. The take records your
   camera movement, instruments/clouds, physical hail and impact visuals,
   music-driven wave displacement and foam, timed weather cues and the mixed audio,
   including volume changes, muting, and music starting or stopping. Click **Stop
   take** when finished. The capture lasts from start to stop, including any silence.
3. Click **Render take**, choose the saved JSON, select a resolution and frame rate,
   and choose the MP4 destination. Wait for **Saved**; **Cancel export** requests
   cancellation. A separate Godot window may appear during rendering.

Takes with a captured conductor start default to **Render conductor score
deterministically**. This re-simulates hail rather than reproducing preview
stalls. Other takes default to faithful replay. Uncheck the option only to
reproduce the captured motion and mixed WAV, including any slowdown that occurred
during an overloaded preview. To render a conductor at the MIDI
score's original tempo **with camera movement**, first configure the scene and
exactly one conductor with its score and musician routes. Start **Capture take**,
play the conductor (with or without looping), and move the camera while it plays.
Stop the take when you have finished the shot. Then choose **Render take** and enable **Render
conductor score deterministically**. Camera position, orientation and field of
view are recorded against the simulation timeline and interpolated during export,
including movement before the conductor starts and after it finishes. If capture
starts mid-score, export includes the score prefix and holds the initial captured
camera until the recorded movement begins. For non-looping scores, a take stopped
before the score ends holds its final camera position for the remainder.
If the preview runs slowly, the same camera
motion can play faster than wall-clock capture because it follows score time.

The renderer re-simulates music at 60 physics steps per second. Non-looping scores
still render one complete pass. For looping scores it repeats the MIDI on the same
continuous timeline through the take's final captured simulation time, including a
partial final cycle. Camera and emergence timing do not reset at loop boundaries.
It stops launching new hail at that endpoint, then lets already-launched hail land
and instrument audio tails finish. Set looping before capture; click **Stop take**
before stopping the conductor. Captures begun mid-score retain the complete score
prefix, including earlier cycles. Older takes containing only the previous
"conductor looped during capture" warning can now render without recapture.
It generates sound from actual simulated impacts and honors musician timing
offsets. New takes also record individual and ensemble rise/lower commands against
score time. The renderer replays the emergence, leaving musician clouds fixed,
and regenerates physical hail-to-water splash sounds, ripples and emergence water
effects. Use **Rise ensemble / Lower ensemble** while the conductor plays during
capture; both faithful replay and deterministic score rendering preserve this
realism. Actual water impacts associated with captured emergence are intentional,
not wrong musical pitches; other wrong pitches and expired/missing notes still
fail validation.
Fire, embers, torch flicker, weather and swarm motion use fixed simulation time
in this mode, so slow rendering does not speed up their animation in the MP4.
For unambiguous camera timing, don't restart the conductor or move the camera
while the conductor alone is paused.
Configure the conductor before capture; changes made after capture begins are
not part of its initial scene. In these ambiguous cases the deterministic export
reports an error rather than silently discarding the camera motion.

This mode uses the initial scene plus captured camera movement and emergence; it
does not replay other manual actions, later scene edits, or the take's mixed WAV.
Configure instruments and musician clouds before capture. Don't cancel an
emergence or let it advance while only the conductor is paused: such a take remains
usable for faithful replay, but deterministic export reports the timing ambiguity.
Older takes cannot reproduce emergence in score mode because they lack its command
track; use faithful replay or capture again. Older takes with camera movement lack the required
score-timing track and must be captured again; static-camera older takes remain
usable. Keep the conductor's MIDI file accessible at its saved path. Rendering may
take longer than real time. It first writes a temporary uncompressed-audio MJPEG AVI
under Godot's user data directory, then converts it to the selected MP4 format.
Ensure that location has sufficient disk space; the temporary AVI must remain
under 4 GiB, so lower the resolution if it reaches the limit. The temporary
files are removed after the export completes or fails.

The JSON is human-readable and stores timed camera positions, rotations, field of
view, wave values, timed performance state and the initial scene settings.
Pre-existing ripples are stored as compressed numerical tile data.
A separate WAV file is saved beside
it; keep both files together when moving or sharing the take. The WAV contains the
actual mixed sound, so default take replay does not require the original music
or cloud MIDI files. Live instruments can be edited/deleted after capture without
changing the saved performance. Reusing the same JSON filename creates a new WAV;
older WAVs are not removed.
The JSON is limited to 1 GiB and the float WAV to just under 4 GiB.
New captures use take format **4**; formats 1-3 remain readable. Hail
trajectories and performance state are sampled on physics ticks, independently
of camera/render sampling. Every actual first contact also records its timestamp,
per-launch hail identity, receiver identity/type, actual note, MIDI velocity,
incoming speed and world-space position. Events are validated before saving and
loading; malformed, duplicate or out-of-range events fail explicitly.

Weather is stored as compact timed command anchors (`weather_track`), including
the initial state, seed, clock, wind phase, snow amount and transition endpoints.
Export reconstructs the weather at each requested frame time, including backward
or repeated seeks, instead of advancing particles from wall-clock time. Snow
follows the recorded camera, not an interactive export camera, and weather does
not rescale the already-recorded wave values a second time.

Island, mood, and advanced ocean settings are captured **at the start
of the take**; changes to these settings during capture are not replayed.
Instrument/cloud changes and impact flashes are replayed from timed samples.
Camera, hail positions, and wave values are interpolated between recorded samples.
Recorded contacts act as extra hail interpolation points so a frame between
physics samples does not cut across an impact. Explicit mallet events start
flashes at the recorded contact time while retaining sampled visual decay.
Backward and repeated seeks restore the same event state without playing sounds.
Hail is replayed visually rather than resimulated, so export speed cannot change
the recorded collisions or double-play their sound. The ocean is simulated
again at export, so individual wave and spray details may differ from the live view.
The camera cannot be steered live during the offline export: record a new take to
change its path. Very low live frame rates can still limit the fidelity of captured
manual camera movements. Automatic flight is sampled at roughly 60 Hz or more even
when the preview runs more slowly; wave values between preview updates are interpolated.
You can start or stop a flight, or take manual control, during capture.

Offline output presets range from SD (854×480) through 8K (7680×4320), at 24, 30,
or 60 fps; the default is 1080p at 60 fps. In take replay, each output frame
advances the simulation by the selected fixed interval and updates each ocean
cascade. Score rendering instead simulates at 60 fps and converts to the chosen
output frame rate. Both run independently of wall-clock rendering speed.
Swarm show rendering draws each simulation step itself, so minimizing or covering
its small render window does not skip any of the show.
FFmpeg encodes H.264/AAC without
control overlays. Rendering can take much longer than the take and uses substantial
GPU memory, CPU time and disk space, particularly at 4K or 8K. Supported dimensions
depend on the GPU; selecting a supported size does not guarantee enough free memory.
If export fails, try a lower resolution. Keep the application open until it reports
completion; cancellation or closing may take time while the current frame and
encoder finish. An existing output is replaced only after a successful export.

#### Diagnosing offline exports

Enable **Debug logging** in the offline rendering options before choosing the MP4
destination. Two uniquely named `.jsonl` logs are written beside that destination;
their filenames also appear in the recording status. They remain available after
success, failure, or cancellation. Debugging applies to new exports only; restart
an already running export to enable it.

The log records the selected settings, GPU and FFmpeg information, and a timestamped
`begin`/`end` pair for each frame stage, including wave updates, waiting for the
draw, GPU readback, image conversion and writing to FFmpeg. Draw-wait records also
include window and viewport state, frame count and GPU memory counters. Frame numbers
start at zero, and end records include elapsed time in milliseconds. If a render stops
progressing, the final `begin`
without a matching `end` identifies the stage that was in progress; it does not
by itself prove which component caused the delay. For example:

```sh
tail -f /path/to/your-output.mp4.debug-*.jsonl
```

The separate `.watchdog.jsonl` log is written by a headless monitor, independently
of the renderer and preview. It records the last worker event and time without
trace changes every five seconds. During a prolonged stall it also records Linux
process and thread states, CPU times, memory and wait channels using `ps`; failures
to obtain those details are recorded. The monitor exits when the job finishes or
the application exits. If it cannot start or stops unexpectedly, the status reports
that diagnostic failure.

Debug logs add per-frame disk writes and may slow rendering. They include local
file paths, FFmpeg arguments and process information; review them before sharing.

On Linux, if Godot crashes with an X11/XCB assertion, a Wayland session may avoid
that display path. For example, with the Flatpak build:

```sh
GODOT_DISPLAY_DRIVER=wayland make run
```

The offline worker also uses Wayland when the preview does. Check `display_driver`
in the debug log's `worker_start` entry to confirm; this is a workaround, not a
guarantee against crashes. Wayland must be available in the graphical session.
During testing, an export stalled waiting for a frame while the Wayland desktop
was locked. Keep the graphical session unlocked during an offline export.

The simulation runs on the GPU. Use a graphical session with Vulkan; headless mode
cannot show or validate the ocean. The music controller adjusts the existing
displacement and foam parameters without replacing the wave generator.

To run the MIDI, WAV, and live ocean integration checks after importing:

```sh
make test
```
