# Zine

**A Zig-native framework for fast, resource-conscious native desktop interfaces.**

Zine aims to make desktop UI development predictable: explicit memory ownership, incremental work, a headless-capable core, optional rendering backends, and reliable native input behavior.

> **Status: 0.0.1 — Architecture Foundation.** This repository is at the beginning of development. There is no usable GUI toolkit or stable public API yet. Platform support and performance claims are not established.

## Goals

- Zig-native core and public API, with no mandatory foreign-language runtime.
- Explicit allocator, ownership, lifetime, and cache policies.
- Headless-first core that can be tested without a window or GPU.
- Incremental layout and rendering preparation.
- Optional CPU and GPU rendering backends.
- Reliable keyboard, focus, Unicode, IME, clipboard, accessibility, and window lifecycle behavior.
- Reproducible benchmarks on modest hardware.

## Intended users

Developers building native desktop tools such as inspectors, debuggers, IDE-adjacent utilities, database clients, dashboards, data viewers, and system utilities.

## Non-goals for the initial milestones

Mobile, web/browser rendering, a full CSS implementation, a game engine, a full-featured code editor, a rich document engine, and a large animation/widget catalog.

## Development

The initial toolchain target is Zig 0.17.1. See [docs/BUILD_SYSTEM.md](docs/BUILD_SYSTEM.md) before building.

The first milestone establishes architecture, memory rules, module boundaries, and a small testable core. Desktop and GPU dependencies are deliberately out of scope.

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md) for milestone definitions and acceptance criteria.

## Design documents

- [Vision](docs/VISION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Memory model](docs/MEMORY_MODEL.md)
- [Headless architecture](docs/HEADLESS_ARCHITECTURE.md)
- [Performance and benchmarks](docs/PERFORMANCE.md)
- [Build system](docs/BUILD_SYSTEM.md)

## License

Apache-2.0. See [LICENSE](LICENSE).
