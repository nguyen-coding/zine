# Architecture (0.0.1)

## High-level shape

The intended dependency direction is:

`application -> public API -> core -> optional services/backends`

The core must not depend on a windowing system, GPU API, renderer, system font service, or platform event loop.

## Planned subsystems

- **Core model:** element identity, state, events, and tree mutation.
- **Layout:** deterministic layout with explicit text-measurement inputs.
- **Invalidation:** independent structure, layout, text, paint, hit-test, and semantics dirty states.
- **Display list:** backend-independent rendering description.
- **CPU renderer:** reference renderer and fallback, introduced only after core contracts stabilize.
- **GPU renderer:** optional backend, not a core dependency.
- **Platform layer:** windows, event loop, keyboard, pointer, IME, clipboard, accessibility, DPI, and lifecycle.
- **Text services:** shaping, bidi, fallback, glyph rasterization, selection, and caret behavior behind explicit interfaces.

These are architectural boundaries, not implemented modules in 0.0.1.

## Identity and updates
Long-lived element references should use stable IDs with generation checks. Raw addresses must not be treated as durable public identity. A local property update should invalidate only the affected state and its actual dependents.

## Profiles (future)
- **Core Only:** state, events, element model, layout contracts, mock input, deterministic clock, injected text metrics. No window/GPU/renderer/system-font initialization.
- **Headless Render:** Core Only plus optional CPU rendering and snapshot output. No window or GPU.
- **Desktop:** native platform integration with a selected CPU or GPU backend.

A profile is supported only when its actual dependency graph and tests demonstrate the promised isolation.
