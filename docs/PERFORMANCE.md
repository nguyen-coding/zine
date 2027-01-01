# Performance and Benchmark Policy

## Claims policy
No claim such as “faster than Rune/GPUI”, “lower memory”, or “zero allocation” is valid without reproducible evidence. Goals and hypotheses must be labelled as such.

## Workload suite (future)
- Empty application and idle window.
- Small form and common controls.
- 1k, 10k, and 50k element trees.
- Sparse updates to a small subset of a large tree.
- Large lists with virtualization.
- Text editing and IME workloads.
- Multiple windows.
- Core-only headless execution.
- Headless CPU snapshots.
- Long-running cache and memory stability.

## Metrics
Cold startup, first usable frame, idle/peak RAM, CPU time, GPU memory, p50/p95/p99 frame time, input-to-present latency, allocation count/bytes, build time/peak build RAM, and binary/package size.

## Fair comparison protocol
Use the same hardware, OS, resolution, fonts, content, build mode, refresh/VSync conditions, and equivalent feature sets. Publish commands, versions, raw measurements, and known limitations. Report CPU-only and GPU-backed results separately.

## Initial engineering targets
- No idle redraw when there is no work.
- No unnecessary layout or paint after a no-op update.
- No renderer/window/font dependencies in Core Only.
- Keep build parallelism bounded for 8 GB RAM machines.

Targets are not achieved results. Numerical thresholds will be set only after baseline workloads and measurement noise are understood.
