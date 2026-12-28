# Headless Architecture

Headless operation is a core architectural requirement, not a special testing hack.

## Core Only
Must be usable without a display server, window, GPU, renderer, or system font. Layout tests use injected text metrics; therefore they test layout behavior against supplied metrics and do not claim to validate real glyph shaping.

## Headless Render
May add an optional CPU renderer, deterministic snapshot output, and explicitly supplied font/image assets. It must not initialize a native window or GPU.

## Desktop
Adds native windows, event processing, keyboard/pointer input, IME, clipboard, accessibility, DPI, and lifecycle integration.

## Verification
Tests should inspect the dependency graph and runtime initialization boundaries. Merely avoiding a code path at runtime is insufficient if the core profile still links or initializes the optional system.
