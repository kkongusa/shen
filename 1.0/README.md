# Shen 1.0

The production application remains on Godot 4.3. See the
[application guide](src/README.md) for setup, controls, capture, and export.

From this directory:

```sh
make
make run
make test
```

Generated resources and local recordings live in `build/waves1`. Version-specific
dependencies remain in `vendor`; shared source assets live in
[../assets](../assets/README.md). The build stages selected assets into this
generation's runtime and maintains its own Godot import cache.

Make production fixes here without introducing dependencies on Shen 2.0.
