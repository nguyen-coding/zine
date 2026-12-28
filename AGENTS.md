# Zine — Repository Instructions

## Project identity
Zine is a Zig-native framework for building native desktop user interfaces. It is not a static-site generator, web framework, browser engine, or game engine.

The current milestone is **0.0.1 — Architecture Foundation**. Do not implement speculative rendering, windowing, GPU, text-shaping, or widget systems in this milestone.

## Non-negotiable principles
1. The core and public API are Zig-native. Do not introduce a mandatory Rust, C++, JavaScript, browser, or managed runtime.
2. Keep the core headless-first. Core logic must not initialize a window, display server, GPU, renderer, or system font.
3. Memory ownership and allocation must be explicit. No undocumented Zine-owned allocation; never promise that all workloads allocate zero bytes.
4. Design for incremental updates. Avoid whole-tree work when a localized change is sufficient.
5. Keep optional systems optional. Do not make a renderer, font engine, image decoder, or platform backend a dependency of the core.
6. Treat keyboard input, focus, Unicode, Vietnamese/CJK IME, clipboard, accessibility, DPI, and lifecycle as foundational requirements—not polish.
7. Make performance claims only from reproducible, apples-to-apples measurements.
8. Keep the project buildable and testable on modest hardware: 8 GB RAM, integrated graphics, and a mid-range mobile CPU are baseline constraints.

## Toolchain and build discipline
- Pin and document the Zig version used by CI. The initial target is Zig 0.17.1.
- Prefer the standard library and small, auditable dependencies.
- Do not add a dependency merely to avoid writing a small amount of code.
- Avoid compiling multiple heavyweight targets in parallel. CI and local instructions must permit a low-memory build.
- Do not add generated binaries, caches, IDE state, or machine-specific paths to Git.

## Engineering rules
- Read the relevant architecture and memory documents before implementing a subsystem.
- Preserve module boundaries; platform-specific code belongs behind explicit backend interfaces.
- Every allocation must have a documented owner, lifetime, and failure path.
- Every cache must have a documented bound and eviction/trim policy.
- Use stable IDs with generation checks for long-lived references; do not expose raw pointers as durable public identity.
- Add focused tests for behavior and regression tests for bugs.
- Tests must not require a display server or GPU unless explicitly marked as desktop integration tests.
- Avoid premature abstraction, speculative public API, and placeholder modules with no behavior.
- Do not claim a profile or platform is supported until its dependency graph and tests prove it.

## Change workflow
1. Inspect the current repository and relevant docs before editing.
2. State the intended scope and acceptance criteria.
3. Make the smallest coherent change.
4. Run formatting, tests, and relevant build checks with bounded parallelism.
5. Report exact commands and results. Distinguish checks run from checks not run.
6. Never overwrite user work or rewrite Git history without explicit approval.

## Hardware-aware defaults
- Keep default builds CPU-only and core-only.
- Do not enable GPU, native windowing, font discovery, or image decoding by default.
- Keep examples and benchmarks small enough for an 8 GB machine.
- Prefer one build/test job when memory use is uncertain.
