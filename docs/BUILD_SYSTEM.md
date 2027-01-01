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
- Installs exactly Zig 0.17.1 (official tarball + SHA-256 verification); the version step fails if `zig version` is not exactly `0.17.1`.
- `zig fmt --check build.zig src/root.zig`
- `zig build`
- `zig build test`
- Single job, no build matrix; bounded parallelism for low-memory hardware.
- Workflow permission: `contents: read` only.

### Checkout behavior
This repository uses Git SHA-256 object format (`extensions.objectformat=sha256`), so CI does not use `actions/checkout` (it inits a default SHA-1 client repo, which fails against a SHA-256 server). Instead, the checkout step:

1. Runs `git clone --no-checkout --depth=1`, which adopts the object format advertised by the server.
2. Fetches the exact ref that triggered the workflow (`git fetch --no-tags --depth=1 origin "$CHECKOUT_REF"`):
   - Push: `refs/heads/foundation/0.0.1`, and `github.sha` is the pushed commit.
   - Pull request: `refs/pull/<number>/merge`, and `github.sha` is the synthetic merge commit for that run. `github.ref_name` (`<number>/merge`) is not a branch name and is never used as one.
3. Checks out `FETCH_HEAD` in detached HEAD mode.
4. Fails immediately unless both the fetched commit and the checked-out `HEAD` exactly equal `github.sha`. A moved branch or updated pull request therefore fails the run instead of silently building a different commit.

Event values are passed to the shell via the step's `env:` block, not interpolated into shell source.

### Inspecting CI results
Open the repository's Actions tab (or `https://github.com/nguyen-coding/zine/actions`) and confirm, for the run under inspection: the event type, the trigger ref, that on push runs `head_sha` equals the final commit SHA (on pull request runs, `head_sha` is the PR merge commit SHA), and that the checkout step printed `Expected SHA` equal to the fetched/actual SHA before the Zig, formatting, build, and test steps.

A successful push run does not prove pull-request support. As of the exact-ref checkout fix, no pull request targeting `main` existed, so the `pull_request` event had no real workflow run yet; treat PR checkout as pending until a genuine `pull_request` run passes on its final commit.

## Compatibility policy
A compiler upgrade requires a deliberate change to the pinned version, CI matrix, and build verification. Do not claim compatibility with other Zig releases until tested.

## Resource-conscious build practices
- One build/test job at a time; avoid parallel heavyweight targets.
- Keep default builds suitable for an 8 GB RAM machine with integrated graphics.
- Do not commit generated binaries, caches, IDE state, or machine-specific paths (see `.gitignore`).
