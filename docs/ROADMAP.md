# Roadmap

## 0.0.1 — Architecture Foundation
- Establish repository rules and product scope.
- Document architecture, memory ownership, headless boundaries, build policy, and benchmark policy.
- Establish the smallest compilable Zig package and test entry point.
- Keep the default dependency graph minimal and builds suitable for an 8 GB machine.

**Acceptance:** pinned Zig version builds the package; unit tests pass; documentation does not claim unimplemented features; no desktop/GPU dependency is pulled into the core.

## 0.1 — Core and Headless
- State, events, element model, stable generational IDs.
- Deterministic headless tests and injected text metrics.
- Layout contracts and explicit memory accounting.

## 0.2 — Desktop Foundation
- One native platform backend.
- Window lifecycle, event delivery, focus, keyboard/pointer input.
- Basic controls and a CPU reference renderer.

## 0.3 — Text and Native Integration
- UTF-8, shaping, bidi, fallback, selection, caret, Vietnamese/CJK IME.
- Clipboard and accessibility.
- Multi-window behavior.

## 0.4 — Rendering and Performance
- Optional GPU backend.
- Incremental display list, batching, bounded caches, virtualization.
- Reproducible benchmark suite and regression tracking.

## 0.5 — Developer Experience
- Layout/tree inspector, invalidation trace, performance overlay, memory diagnostics.
- Examples, cookbook, API docs, packaging.

## 1.0 — Production Readiness
- Stable public API and supported-platform matrix.
- Native input/accessibility test coverage.
- Documented memory limits and benchmark methodology.
- Release and compatibility policy.

Milestones are gates, not calendar promises. A milestone does not advance because code exists; it advances when its acceptance criteria are tested.
