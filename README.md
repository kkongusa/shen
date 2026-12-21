# shen

The music-reactive ocean prototype lives in [sandbox/waves1](sandbox/waves1/README.md).
On Linux x86_64, install Godot 4.3, Node.js, `make`, CMake, and rsync, then run:

```sh
make
make run
```

The first build compiles the vendored ImGui extension and imports Godot resources.
It requires a graphical Vulkan session. See the prototype README for native
compiler dependencies, Flatpak usage, and recording requirements.