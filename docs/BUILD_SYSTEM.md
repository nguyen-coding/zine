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
- Triggered on pushes to `main` and `foundation/0.0.1`, and on pull requests targeting `main`.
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
   - Push: `refs/heads/<branch>` for the pushed branch (e.g. `refs/heads/main` or `refs/heads/foundation/0.0.1`), and `github.sha` is the pushed commit.
   - Pull request: `refs/pull/<number>/merge`, and `github.sha` is the synthetic merge commit for that run. `github.ref_name` (`<number>/merge`) is not a branch name and is never used as one.
3. Checks out `FETCH_HEAD` in detached HEAD mode.
4. Fails immediately unless both the fetched commit and the checked-out `HEAD` exactly equal `github.sha`. A moved branch or updated pull request therefore fails the run instead of silently building a different commit.

Event values are passed to the shell via the step's `env:` block, not interpolated into shell source.

### Inspecting CI results
Open the repository's Actions tab (or `https://github.com/nguyen-coding/zine/actions`) and confirm, for the run under inspection: the event type, the trigger ref, that the checkout step printed `Expected SHA` equal to the fetched/actual SHA, and that the Zig, formatting, build, and test steps then passed.

Do not conflate three different SHAs:

- **Workflow run API `head_sha`**: on `push` runs, the pushed commit; on `pull_request` runs, the pull request **source-branch HEAD**.
- **`github.sha` / `$GITHUB_SHA`** (what checkout asserts): on `push`, the pushed commit; on `pull_request`, the ephemeral **synthetic merge commit** at `refs/pull/<number>/merge` created for that run. The workflow fetches that merge ref and fails unless the fetched and checked-out commits exactly equal `$GITHUB_SHA`.
- **GitHub merge commit** (`merge_commit_sha`): created only when a pull request is merged. It is a separate two-parent commit and equals neither value above.

A successful push run does not prove pull-request support; each event type needs its own run. Both are now proven (see Verification history).

### Verification history

- Push run [53110428407](https://github.com/nguyen-coding/zine/actions/runs/53110428407): `push` to `foundation/0.0.1` at `1869c858496133c31b8af855e9a09b8523d9335dc948660973cd123232f2f1f7` — checkout, Zig 0.17.1 installation and version verification, formatting, build, and tests all succeeded. API `head_sha` is that pushed commit.
- Pull request run [53111062266](https://github.com/nguyen-coding/zine/actions/runs/53111062266): `pull_request` for PR #1 (`foundation/0.0.1` → `main`) — the same steps all succeeded. API `head_sha` is the source HEAD `1869c858496133c31b8af855e9a09b8523d9335dc948660973cd123232f2f1f7`; checkout instead fetched `refs/pull/1/merge` and validated it against `$GITHUB_SHA` (the synthetic merge commit, whose exact value is recorded only in that run's logs and is not reproduced here).
- PR #1 was then merged, creating merge commit `3767886284d3f87ead0090f5ebb2bb554e3f0a177315f56369d145f2511e9a41` (parents `14c21fdc0d05d18a34f59979b07499a1efdb31f90895a5783fe9ce04de6a6be1` and `1869c858496133c31b8af855e9a09b8523d9335dc948660973cd123232f2f1f7`). This merge-time commit is distinct from both runs' `head_sha` values and from the synthetic merge commit validated during the pull request run.

## Compatibility policy
A compiler upgrade requires a deliberate change to the pinned version, CI matrix, and build verification. Do not claim compatibility with other Zig releases until tested.

## Resource-conscious build practices
- One build/test job at a time; avoid parallel heavyweight targets.
- Keep default builds suitable for an 8 GB RAM machine with integrated graphics.
- Do not commit generated binaries, caches, IDE state, or machine-specific paths (see `.gitignore`).
