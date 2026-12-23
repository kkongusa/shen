# Godot version assessment for Shen 2.0

Assessment date: 23 December 2026

Local baseline: Shen `d912435`, Godot `4.3.stable.mono.flathub.77dcf97d8`

Repository layout note: source links below follow the subsequent `1.0/`
relocation. The engine assessment and baseline behavior are unchanged.

## Executive recommendation

**Develop Shen 2.0 against Godot 4.8.x, retain 4.7.2 as a comparison/fallback candidate, and leave the working Shen 1.0 production installation unchanged for now.**

Godot 4.8 is the latest stable release, but it shipped on 10 December: only 13 days before this assessment. It is an appropriate development target, not an already-qualified production dependency. Godot 4.7.2 has had more time in use and remains supported; that does not prove it is more reliable for Shen. Compare both on representative workloads before choosing the production build. [S1][S2]

The strongest reasons to move beyond 4.3 are:

1. A supported engine branch with ongoing fixes.
2. Better shader/pipeline startup behavior and asynchronous GPU readback APIs.
3. New rendering options useful for polished ocean/music videos.
4. A production-ready alternative physics backend, to evaluate separately.

Neither a render farm nor the proposed shared scene-runtime package requires waiting for a future engine release or adopting C++. Do not wait for Godot 4.9 or 5 on the assumption that either will deliver a particular rendering architecture.

**Scope and confidence:** This report combines inspection of Shen's code and installed engine with official upstream documentation. No newer engine was installed, no migration was performed, and no Shen benchmark was run on 4.7 or 4.8. Performance benefits below are opportunities, not measured Shen improvements.

## 1. What Shen actually uses today

| Area | Verified baseline | Consequence for an upgrade |
| --- | --- | --- |
| Engine | Installed launcher reports `4.3.stable.mono.flathub.77dcf97d8`; [project configuration](../1.0/src/project.godot) declares 4.3 / Forward Plus. | This is a five-minor-version move to 4.8, not a patch update. |
| Build | [Build script](../1.0/build_support/build-waves1.sh) explicitly accepts only `4.3.*` and builds the native extension for Linux x86_64. | A newer executable alone will not pass the current build. Change the guard only in the future migration work. |
| GPU simulation | [Ripple simulation](../1.0/src/ripple_sim.gd) and the [ocean rendering wrapper](../1.0/vendor/GodotOceanWaves/assets/render_context.gd) use RenderingDevice, compute shaders, storage buffers, and texture arrays. | Preserve a RenderingDevice-capable renderer. OpenGL Compatibility is not a full-fidelity fallback. |
| GPU memory | Ripple simulation allocates two 256 x 256 x 128 RG32F arrays: approximately 128 MiB, before other resources. | Asset texture streaming will not automatically reduce these explicit allocations. |
| Native extension | [ImGui extension manifest](../1.0/vendor/imgui-godot/gdext/imgui-godot-native.gdextension) sets minimum engine 4.2; its [vendored API description](../1.0/vendor/imgui-godot/gdext/godot-cpp/gdextension/extension_api.json) targets 4.2.2. | Old bindings are a qualification item, not proof of incompatibility. |
| Physics | Physical hail uses rigid bodies and fixed-step collision timing. The project does not explicitly override the physics backend. | Pin the existing Godot Physics backend initially; do not combine migration with an accidental Jolt switch. |
| Export | [Offline worker](../1.0/src/offline_worker.gd) waits for frame draw, synchronously reads the viewport, converts to RGB8, then pipes frames to FFmpeg. | Readback and encoding remain separate potential bottlenecks after an engine upgrade. Current video output is SDR. |
| Language/runtime | The installed engine is the Mono edition, but no C# project or source files were found in Shen's application source. | A non-.NET engine build is a candidate for simpler worker deployment, subject to plugin qualification. |
| Desktop dependency | [Current operating notes](../1.0/src/README.md) document graphical Vulkan requirements and export problems when a Wayland session locks. | A new engine is not evidence that unattended rendering or lock behavior is fixed. Test it explicitly. |

## 2. Release and support landscape

The following is a dated snapshot, not a promise of future support. Dates and maintenance versions come from the official archive; support levels come from the release policy. [S1][S2]

| Branch | Initial stable release | Status on assessment date | Fit for Shen |
| --- | --- | --- | --- |
| 4.3 | August 2024 | End of life | Keep the known-working installation for near-term content production, not as the new long-term platform. |
| 4.4 | March 2025 | End of life | Important cumulative features, but not a sensible new target. |
| 4.5 | September 2025 | End of life | Same: useful improvements, insufficient support runway. |
| 4.6 | January 2026 | Security/platform fixes only | Better than 4.3, but little reason to select it over a qualified newer branch. |
| 4.7 | 18 June 2026 | Full support; latest patch 4.7.2, 18 August | Useful supported comparison/fallback candidate. |
| 4.8 | 10 December 2026 | Latest stable; full support | Recommended Shen 2.0 development target, pending qualification. |
| 4.9 / `master` | Q2/Q3 2027, estimated | Development | Monitor; do not make delivery depend on the date or unshipped features. |
| 5 | No announced timeline | Not a dated release target | Do not wait for it. |

Godot has **no LTS release**. Its policy guarantees support at least until the next minor release has received its first patch, with further maintenance on a best-effort basis. Consequently, 4.7 is a short-term alternative, not a multi-year refuge. Plan modest, tested upgrades rather than expecting to pin 4.8 indefinitely. [S2]

Keeping 1.0 on an end-of-life engine is a time-to-market tradeoff. Retain the known-working binary and dependencies, use trusted inputs, and avoid exposing its editor/worker as a public service. This does not substitute for maintenance.

## 3. What changed after 4.3

These are selected, cumulative shipped capabilities relevant to Shen, not an exhaustive changelog.

| Release | Relevant changes | Shen-specific value and limitations |
| --- | --- | --- |
| **4.4** | Ubershaders and pipeline precompilation; asynchronous buffer/texture readback; AgX tone mapping; opt-in 3D physics interpolation; experimental built-in Jolt; native Metal backend; wider script/resource UID use. [S3][S8][S9][S10] | Reduced interactive startup/first-use hitches; an opportunity to pipeline exports; better highlight handling; smoother visual motion. None automatically accelerates Shen's custom compute pipelines or preserves its current look. |
| **4.5** | Export-time shader baker; SMAA 1x; custom loggers and release-build script backtraces. [S4][S8] | Faster worker cold starts in suitable packaging, another antialiasing option, and better unattended-job diagnostics. Shader baking is not a replacement for GPU pipeline compilation. |
| **4.6** | Production-ready Jolt, default for new 3D projects; substantial screen-space reflection improvements; LibGodot; Direct3D 12 default for new Windows projects. [S5] | Potentially stronger physics and ocean reflections, plus optional engine embedding. Existing project settings are preserved, but a newly created Shen runtime project needs explicit backend choices. |
| **4.7** | Rectangular AreaLight3D; HDR display output, including Linux Wayland; DrawableTexture2D. [S6] | More lighting options for instruments and a potential HDR preview path. These do not automatically improve the custom water shader or produce HDR video files. |
| **4.8** | Experimental texture mip streaming in Forward+/Mobile; directional screen-space contact shadows; multi-bounce AO approximation; Trail3D; non-allocating typed physics queries; shader-cache consistency improvements. [S7] | More scalable scenery assets, contact detail around small objects, optional hail trails, and lower allocation pressure where query-heavy code adopts new APIs. Streaming does not manage Shen's custom simulation arrays. |

### Highest-value engineering opportunity: GPU readback

Godot 4.4 added `buffer_get_data_async` and `texture_get_data_async`; they are absent from the 4.3 RenderingDevice reference and present in 4.4. The current API documents delayed callbacks carrying the data from the request time. [S9][S10]

Shen currently blocks on viewport image readback for every frame. A 2.0 prototype could use a bounded queue of GPU readbacks, track frame numbers, and feed completed frames to the encoder in order. It must handle final queue draining, errors, memory limits, and cancellation.

This is **not a drop-in replacement** for `get_image()`: viewport resource access, formats, render-thread ownership, and synchronization need a working prototype. GPU-to-CPU bandwidth and FFmpeg can still dominate. Do not promise a speedup until the complete export is measured.

### Highest-value visual opportunities

- **AgX:** evaluate bright sky, foam, and reflective-instrument highlights. It changes grading; do not enable it silently in existing scenes.
- **Improved SSR:** worth testing on water, but screen-space reflections are still screen-space, not ray tracing. The ocean shader's material/transparency path matters.
- **Area lights and contact shadows:** potentially useful for making instrument geometry and hail contacts read more clearly.
- **SMAA versus current AA:** compare thin mallet bars, moving hail, shoreline edges, and temporal shimmer.
- **Texture streaming:** experimental, and worth evaluating only if growing scenery assets make Shen VRAM-bound. Leave it disabled initially. Offline rendering needs texture residency settled before accepting a frame; visible low-mip transitions are not acceptable final output.

HDR is a separate deliverable. Godot's HDR **display** support does not change Shen's RGB8/H.264 SDR export into an HDR master. Higher-precision capture, transfer functions, color conversion, codec settings, and metadata need an end-to-end export design. [S6]

## 4. GPU support and Ubuntu rendering workers

### Keep Forward+ / Vulkan as the first target

Godot's RenderingDevice-based renderers use Vulkan, Direct3D 12, or Metal, depending on platform. Compatibility uses OpenGL and does not provide Shen's required compute capabilities. [S11][S12]

The native Metal backend introduced in 4.4 is relevant to future Apple machines. Direct3D 12's newer default is relevant to Windows. Neither is an Ubuntu speedup. Likewise, 4.7's Vulkan subsampled-image gains concern Mobile/XR foveated rendering, not Shen's desktop Forward+ ocean. [S3][S5][S6]

For Ubuntu, qualify the actual GPU, Vulkan driver, storage-image formats, texture-array limits, and available VRAM. A newer Godot version does not turn a CPU-only server into a practical full-fidelity ocean renderer.

Do not silently accept renderer fallback: 4.4 introduced automatic fallback to Compatibility when modern backends are unavailable. A worker should explicitly fail capability checks rather than return a video with missing simulations. [S3][S11]

### Ordinary headless mode still does not render this scene

The **4.8 RenderingServer reference explicitly says** `--headless` disables rendering. Both global and local RenderingDevice creation/access return null in that mode. Therefore an ordinary `godot --headless` worker is not the solution for Shen's ocean frames. [S13]

Distinguish a server with no physical monitor from Godot's rendering-disabled headless mode. An unattended GPU worker needs a separately validated GPU-capable display/offscreen arrangement. This assessment did not prove a new offscreen deployment recipe or a fix for the current Wayland-lock problem. Session lifecycle, compositor behavior, GPU permissions, and rendered output must be tested before farm deployment.

### An engine upgrade does not supply a render farm

The releases reviewed do not supply Shen's job coordinator, immutable take bundles, retries, distributed checkpoints, or final audio/video assembly.

For 2.0, start with **whole-take jobs on individual GPU workers**. Distribute independent takes before splitting a single take into frame ranges. CPU-only servers can handle scheduling, storage, and suitable encoding tasks.

Single-take distribution still requires exact simulation history or checkpoints: Shen's ripple fields and accumulated ocean foam are stateful. Engine shader-cache improvements do not make physics or GPU simulation bit-identical across different machines.

## 5. Shared runtime versus LibGodot

The proposed shared Shen scene runtime remains primarily **GDScript, scenes, shaders, resources, and assets**, pinned to a particular engine and package revision. Both the authoring application and render workers can consume it without embedding Godot.

One relevant update to our earlier discussion: **LibGodot shipped in 4.6**, enabling embedding Godot inside desktop applications on Linux, Windows, and macOS. It is a real option, not merely a hypothetical future C++ interface. [S5]

However, embedding introduces host-loop, initialization, threading, and shutdown responsibilities; 4.8 includes further main-thread/lifecycle safeguards. [S7] It does not inherently solve rendering distribution or improve throughput.

**Recommendation:** begin with ordinary Godot processes plus a shared scene package and external coordinator. Evaluate LibGodot only if a concrete host-integration requirement justifies its extra lifecycle complexity.

## 6. Migration risks specific to Shen

### A. Preserve physical and musical behavior

First pin **Godot Physics**, gravity, physics tick rate, and collision settings. New projects on 4.6+ default to Jolt, so a newly extracted runtime could otherwise behave differently from the migrated authoring project. [S5]

Only after parity should Jolt be tested as an explicit feature change. Different collision behavior can affect which bar is struck, when sound starts, bouncing, and ring-out. Physics interpolation smooths presentation; it is not a guarantee of better collision or MIDI timing.

Existing takes replay recorded hail positions and audio, whereas new live performances exercise physics again. Test both. Retain the [MIDI test's](../1.0/src/tests/midi_hail_test.gd) requirement that every scheduled note produces exactly one physical impact within one physics tick.

### B. Audit custom rendering and threading

Shen issues main-RenderingDevice operations from scene code and owns GPU resource teardown. Newer documentation explicitly provides `RenderingServer.call_on_render_thread` for accessing rendering internals on the correct thread. [S13]

Audit creation, dispatch, readback, publication of textures, and destruction together. This is a migration risk, **not an observed failure on 4.8**. Merely switching on a separate rendering thread is not a safe optimization.

Review the water material against newer SSR, depth-buffer, fog, and transparency behavior. In particular, 4.8 documents changed depth resolving after the transparent pass; check applicability instead of assuming unchanged output. [S14]

### C. Qualify ImGui and native builds

Godot's documented direction is that extensions targeting an older supported 4.x API should work on newer minor engines, with the historical 4.0 exception. That policy does not certify Shen's specific ImGui build. [S15]

Test loading, input, window behavior, drawing, and shutdown; rebuild from pinned sources as necessary. The 4.8 migration guide also documents stricter rejection of GDExtension members that shadow superclass members. Inspect actual errors before replacing dependencies. [S14]

### D. Make packaging reproducible

- Replace the 4.3-only build assumption only in an isolated migration branch/worktree.
- Audit staging for newer `.uid` sidecars; the current explicit source globs do not include them.
- Read all intervening migration guides, not just 4.7-to-4.8. [S14]
- Keep engine executable, import/export tooling, native libraries, scene package, and asset versions aligned.
- If retaining .NET, account for 4.8's .NET 10 minimum. Do not introduce .NET solely because the current launcher happens to use a Mono build. [S14]
- Pin every submitted take to an immutable renderer release. Preview and workers must not silently use different engine/runtime versions.

## 7. Roadmap: what to wait for, and what not to

**Shipped now:** the 4.4-4.8 capabilities above are sufficient to investigate a supported shared runtime and GPU-worker architecture.

**Upcoming:** the official policy lists 4.9 development with a Q2/Q3 2027 estimate. That is not a guaranteed ship date or a commitment that any individual proposed feature will land. Godot 5 has no published timeline. [S2]

No verified release commitment found in the reviewed sources justifies waiting for automatic distributed rendering, pooled multi-GPU execution, deterministic cross-GPU simulation, or zero-copy hardware video export. Do not treat proposals or general optimization work as delivered Shen capabilities.

Revisit the target at the 2.0 production freeze. Use the latest **qualified patch** of the chosen supported minor; do not automatically follow `master` or change the renderer underneath existing jobs.

## 8. Proposed qualification plan

This is recommended follow-up work, not work performed for this report.

1. **Protect production:** retain Shen 1.0, its exact engine/native dependencies, and representative take JSON/WAV/assets. Use a separate 2.0 worktree and separate imported-resource/build directories.
2. **Establish parity first:** port to 4.8 without enabling Jolt, new grading, new lighting, interpolation, or streaming. Make only compatibility changes initially.
3. **Run the relevant existing tests:** instrument instances, clouds, physical MIDI impacts, live-take capture/replay, ripple continuity and state restoration, offline video, and audio synchronization. Update tests only for intentional behavior changes.
4. **Compare 4.8 with 4.7.2 when practical:** keep a baseline-compatible test scene before using 4.8-only APIs. Compare the same resolution, settings, assets, hardware, driver, and take. Do not assume one project using 4.8 features opens unchanged in 4.7.
5. **Measure complete exports:** separate cold startup/import, shader compilation, steady-state frame rendering, GPU readback, pipe/encoding, peak RAM/VRAM, and final wall time. Use repeated runs and report median and range, not a single best FPS.
6. **Exercise unattended operation:** test desktop lock/unlock, display loss, cancellation, worker restart, and consecutive jobs. Require valid complete frames and explicit errors, not merely a successful process exit.
7. **Adopt improvements individually:** prototype asynchronous readback first if measurements show a bottleneck; then evaluate new visuals and Jolt independently.

Suggested promotion gates:

| Gate | Required evidence |
| --- | --- |
| Functional parity | Relevant existing tests pass; no missing/duplicate impacts; MIDI collision timing remains within the existing one-tick tolerance. |
| Visual parity | Reviewed reference frames and full clips show no missing ocean/ripples, tile seams, hail trajectory changes, shader errors, or unintended grading changes. Define numerical image tolerances after measuring normal same-engine variation. |
| Capture/audio | Capture starts during an active performance; export includes instruments and recorded hail; no doubled audio. Preserve the existing performance-take audio test and verify end-to-end A/V alignment. |
| Output integrity | Expected resolution and frame count, valid final container, no blank frames, and clean completion/error reporting. |
| Stability | A representative long take and repeated sequential jobs complete on every proposed worker class, including the intended unattended session arrangement. This is a qualification gate, not a claim of exhaustive reliability. |
| Performance | A documented end-to-end comparison explains any regression; accept one only for an intentional, worthwhile quality or reliability improvement. |
| Reproducibility | Identical release identity across preview and workers; repeatable results on the qualified configuration, without assuming heterogeneous GPUs are bit-identical. |

**Bottom line:** protect Shen 1.0's production momentum; use **Godot 4.8.x as Shen 2.0's development target**; qualify rather than assume its advantages; keep **4.7.2 as a temporary supported alternative**. The highest-value near-term gains are supportability, rendering/diagnostic improvements, and an export-readback optimization opportunity, not a reason to postpone content creation.

## Sources

All sources below are official Godot publications or API references, accessed 23 December 2026. Local links above refer to Shen's inspected baseline.

- **[S1]** [Release archive](https://godotengine.org/download/archive/) - stable versions and dates.
- **[S2]** [Release policy and support table](https://docs.godotengine.org/en/4.8/about/release_policy.html) - support, no LTS, 4.9 estimate, and no Godot 5 timeline.
- **[S3]** [Godot 4.4 release overview](https://godotengine.org/releases/4.4/).
- **[S4]** [Godot 4.5 release overview](https://godotengine.org/releases/4.5/).
- **[S5]** [Godot 4.6 release overview](https://godotengine.org/releases/4.6/).
- **[S6]** [Godot 4.7 release overview](https://godotengine.org/releases/4.7/).
- **[S7]** [Godot 4.8 release overview](https://godotengine.org/releases/4.8/) and [texture streaming documentation](https://docs.godotengine.org/en/4.8/tutorials/rendering/texture_streaming.html).
- **[S8]** [Pipeline compilation and shader baker documentation](https://docs.godotengine.org/en/4.8/tutorials/performance/pipeline_compilations.html).
- **[S9]** [4.3 RenderingDevice API source](https://github.com/godotengine/godot/blob/4.3-stable/doc/classes/RenderingDevice.xml) versus [4.4 RenderingDevice API source](https://github.com/godotengine/godot/blob/4.4-stable/doc/classes/RenderingDevice.xml) - asynchronous readback API availability.
- **[S10]** [Current RenderingDevice API](https://docs.godotengine.org/en/4.8/classes/class_renderingdevice.html#class-renderingdevice-method-texture-get-data-async) - readback semantics and bandwidth caveats.
- **[S11]** [Renderers and capabilities](https://docs.godotengine.org/en/4.8/tutorials/rendering/renderers.html).
- **[S12]** [Compute shader documentation](https://docs.godotengine.org/en/4.8/tutorials/shaders/compute_shaders.html).
- **[S13]** [RenderingServer API](https://docs.godotengine.org/en/4.8/classes/class_renderingserver.html), also [4.8 API source](https://github.com/godotengine/godot/blob/4.8-stable/doc/classes/RenderingServer.xml) - headless behavior, RenderingDevice access, and render-thread calls.
- **[S14]** Migration guides: [to 4.4](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.4.html), [to 4.5](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.5.html), [to 4.6](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.6.html), [to 4.7](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.7.html), [to 4.8](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.8.html).
- **[S15]** [GDExtension C++ getting started and compatibility guidance](https://docs.godotengine.org/en/4.8/tutorials/scripting/cpp/gdextension_cpp_example.html).
