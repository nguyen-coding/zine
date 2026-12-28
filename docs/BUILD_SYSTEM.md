# Build System

## Initial toolchain
The initial target is Zig 0.17.1. Pin the exact compiler in CI and record the version in build logs. Do not silently mix compiler versions.

## Build goals
- Default build remains CPU-only and core-only.
- Optional desktop, text, image, and GPU dependencies are introduced only with explicit build options.
- CI must support a single-job or otherwise memory-bounded build.
- Build artifacts stay under Zig's standard cache/output directories and are not committed.

## Initial commands

```sh
zig version
zig build
zig build test
```

Expected compiler version: `0.17.1`.

## Compatibility policy
A compiler upgrade requires a deliberate change to the pinned version, CI matrix, and build verification. Do not claim compatibility with other Zig releases until tested.
