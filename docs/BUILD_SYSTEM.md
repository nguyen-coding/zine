# Build System

## Initial toolchain
The pinned compiler is exactly **Zig 0.17.1**. CI installs this exact release and records `zig version` in build logs. Do not silently substitute or mix compiler versions. A compiler upgrade requires a deliberate change to the pinned version, CI configuration, build verification, and this document.

### Compiler provenance (CI)
CI downloads Zig 0.17.1 from the official Zig release index
(`https://ziglang.org/download/index.json`) and verifies the SHA-256 of the
`zig-x86_64-linux-0.17.1.tar.xz` tarball before extracting it. The shasum is
recorded in `.github/workflows/ci.yml` and matches the value published by
ziglang.org. No unofficial or repackaged compiler binary is used.

## Build goals
- Default build remains CPU-only and core-only.
- Optional desktop, text, image, and GPU dependencies are introduced only with explicit build options.
- CI must support a single-job or otherwise memory-bounded build.
- Build artifacts stay under Zig's standard cache/output directories and are not committed.
- No windowing, graphics, renderer, font, or image dependency is pulled into the default build.

## Initial commands

```sh
zig version
zig fmt --check build.zig src/root.zig
zig build
zig build test
```

Expected compiler version: `0.17.1`.

## CI checks
Defined in `.github/workflows/ci.yml`:
- Triggered on pushes to `foundation/0.0.1` and on pull requests targeting `main`.
- Installs exactly Zig 0.17.1 (official tarball + SHA-256 verification).
- `zig fmt --check build.zig src/root.zig`
- `zig build`
- `zig build test`
- Single job, no build matrix; bounded parallelism for low-memory hardware.
- Workflow permission: `contents: read` only.

## Compatibility policy
A compiler upgrade requires a deliberate change to the pinned version, CI matrix, and build verification. Do not claim compatibility with other Zig releases until tested.

## Resource-conscious build practices
- One build/test job at a time; avoid parallel heavyweight targets.
- Keep default builds suitable for an 8 GB RAM machine with integrated graphics.
- Do not commit generated binaries, caches, IDE state, or machine-specific paths (see `.gitignore`).
