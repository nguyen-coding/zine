# Zine 0.1 — CORE_SPEC: Core & Headless Contracts

- **Status:** Design specification (normative contracts for the 0.1 implementation), revised after Agent G adversarial review.
- **Baseline:** `main` @ `e66ab6f87d299b93085707d5de6b77b5b92d2e803a079b17ea848c873b5bdf20`. Companions: [PRD_0.1](PRD_0.1.md), [TECHNICAL_DESIGN_0.1](TECHNICAL_DESIGN_0.1.md), [DECISIONS_0.1](DECISIONS_0.1.md).
- `App` is the single public type and the only way applications interact with Core. There is no public `Tree` type and no alias: an `App` owns the one element tree, and all operations below are `App` methods. (Internal storage types are private.)
- Conceptual signatures are specification examples in Zig 0.17.1 syntax. Contracts marked **stable-for-0.1** must not change during 0.1 implementation without a DECISIONS entry; details marked *evolvable* may be tuned by measurements.

## 1. Core responsibilities
Node identity/storage; tree structure/mutation; per-node core data (payload, borrowed text, layout props, cached rect, dirty bits); bounded event queue + targeted dispatch; invalidation propagation; reference layout over injected metrics; capacity/occupancy and debug-counter reporting (§13).

## 2. Non-responsibilities (0.1)
Windowing, rendering, font discovery/shaping/rasterization, image decoding, platform event loops, real input semantics, clipboard, accessibility, theming, animation, persistence, threading, clocks/time sources, logging sinks, global/singleton state.

## 3. Public API principles
1. Allocator-first: `App.init(persistent, frame_backing, config)`; backing allocators are app-owned and must outlive the `App`.
2. Init/deinit symmetry: fallible `init` unwinds fully on failure; `deinit` never allocates/fails, poisons the value, and (see §8) runs the removal hook for every live node.
3. No hidden allocation: every allocation lists its domain in §6. No per-node/per-event heap allocation.
4. Borrowed vs owned stated per function, with valid-until points (§5).
5. Named error sets only (`Error`, §7); no `anyerror`, no inferred sets in public signatures.
6. Identity is `NodeId` values; `*Slot` is never exposed.
7. Host-driven: no loop/thread/clock in Core.
8. `App` is **move-only**: `init` returns it by value; copying it after init aliases internal array/arena headers and is a contract violation (Zig has no field privacy — all fields are opaque by convention; only methods are API).

## 4. Module boundaries (downward only)
| Module (file) | Provides | Depends on |
|---|---|---|
| `core/id.zig` | `NodeId`, generation policy | std only |
| `core/storage.zig` *(internal)* | Slot array + freelist | `id` |
| `core/tree.zig` | `App` (tree ops, payload, hooks, invalidation, `validate`) | `id`, `storage`, `event` |
| `core/event.zig` | `Event`, `Payload`, ring queue, `DispatchResult`, `HandlerFn` | `id` |
| `core/metrics.zig` | `TextMeasurer` vtable, `Metrics` | std only |
| `core/layout.zig` | Milli-pixel geometry, `LayoutProps`, reference layout | `tree`, `metrics` |
`src/root.zig` re-exports the public modules depth-1 (D13). Flat root surface: `App, NodeId, Event, Payload, DispatchResult, HandlerFn, NodeRemovedHook, Config, Error, DirtyMask, TextMeasurer, Metrics, Size, Rect, LayoutProps, version` (module namespaces mirror the same declarations). Forbidden in Core non-test code: windowing/GPU/renderer/font/image APIs; `std.process`, `std.fs`, `std.net`, `std.Thread`, real-time reads, `std.crypto.random`, `std.posix`/`std.c`/`@cImport`, `linkSystemLibrary`, `std.debug.print`/default logging (colocated *tests* may print; the CI audit strips test blocks before grepping — TECHNICAL_DESIGN §10).

## 5. Data ownership
| Data | Owner | Lifetime / valid-until |
|---|---|---|
| Backing allocators | Application | Must outlive `App` |
| `App` struct, slot array, ring, scratch | Zine (persistent allocator) | `init` → `deinit` |
| Frame arena chunks | Zine `ArenaAllocator` over app `frame_backing` | Until `App.resetFrame()` or `deinit`; slices obtained via `frameAllocator()` are valid only until the next reset |
| Node payloads | Application | App frees its own state in the removal hook (§9) |
| Node text slices | Application (borrowed) | Until app replaces the text, edits it in place + invalidates (see §9 in-place rule), deletes the node, or deinits |
| Event payload pointers/text | Application (borrowed) | Until the handler returns (the event is popped before invocation; the payload stays valid during the call, §9) |
| Cached rects | Zine | After a successful flush until the next layout-affecting mutation; `rect()` on a never-flushed node returns `.zero` |

## 6. Memory contracts (allocation domains)
| Domain | Allocator | Growth | Failure |
|---|---|---|---|
| Node storage | persistent | Grow-on-demand (~1.5×); freelist reuse; `reserveNodes` | Op fails, tree unchanged |
| Event queue ring | persistent | Fixed capacity from config; never grows on enqueue | `QueueFull`, queue unchanged |
| Subtree-collect / layout-stack scratch | persistent | Grow-to-high-water, retained | Op/flush aborts before any mutation/write (reserve-first, §10) |
| Frame arena | `frame_backing` via internal `ArenaAllocator`, exposed by `App.frameAllocator()` | Chunk growth; `App.resetFrame()` → `.retain_with_limit(config.frame_arena_limit)` | App-callback allocations surface `OutOfMemory` to the app. **Core paths allocate nothing from the arena in 0.1** (D10/U7) |
Grow-before-link on every mutation; no `*Slot` across allocation/callback; `deinit` order: live-node hooks → frame arena → persistent storage.

## 7. Error model
`pub const Error = error{ OutOfMemory, InvalidNodeId, OutOfNodes, InvalidConfig, InvalidOperation, QueueFull, ReentrantMutation, RootAlreadyExists }` *(stable-for-0.1)*
- **Fail-the-operation** (insert/set*/enqueue/reparent/delete): on error, tree/queue unchanged. Subtree delete collects scratch before detaching.
- **Fail-the-flush:** capacity reservation is the only fallible step and precedes all rect writes; on error, dirty bits and previously published rects are intact.
- **InvalidConfig**: `max_nodes == 0`, `max_nodes > 0xFF_FFFF`, `queue_capacity == 0`, or `frame_arena_limit == 0` at init.
- **InvalidOperation**: reparent creating a cycle, reparenting the root, iterator used after structural mutation.
- Programmer errors (internal invariant violation, double `deinit`, calling `App` methods from hook/measurer callbacks): `std.debug.assert` in Debug, documented preconditions otherwise. Conditions reachable via plausible public misuse are real error returns in all build modes.
- Stale-target dispatch is **not** an error (`DispatchResult.dropped_stale`, §9).

## 8. Lifecycle and Config
```zig
pub const Config = struct {
    max_nodes: u32 = 65536,               // caps slot-array length (live + dead + retired)
    queue_capacity: u32 = 256,            // fixed ring capacity
    frame_arena_limit: usize = 1 << 20,   // retain_with_limit bound for resetFrame()
    on_node_removed: ?NodeRemovedHook = null,
    hook_ctx: ?*anyopaque = null,
};
pub const NodeRemovedHook = *const fn (ctx: ?*anyopaque, id: NodeId, kind_tag: u16, payload: ?*anyopaque) void;
```
`App.init(persistent, frame_backing, config) Error!App` → `createRoot` (second call while a root exists → `RootAlreadyExists`; after removing the root, `createRoot` is allowed again) → ops → `App.deinit`.
**Deinit hook rule (stable-for-0.1):** `deinit` invokes `on_node_removed` exactly once for every *live* node, children-before-parents, using a stackless link walk (no allocation, cannot fail); nodes already removed got their hook at removal time. The §16 TECHNICAL_DESIGN example relies on this to free its label. During hooks (removal or deinit) the app must not call any `App` method (notification-only; see reentrancy matrix in TECHNICAL_DESIGN §6).

## 9. Identity, state, and event contracts
- **`NodeId`** *(stable)*: `packed struct(u64){ index: u24, generation: u40 }`; generation 0 never issued (zero = null). Freeing increments the slot's next-generation; exceeding 2^40−1 **retires** the slot (never wraps). Validation: index in range ∧ alive ∧ generation equal.
- **Queries:** `rect(id) Error!Rect`, `dirty(id) Error!DirtyMask` (own bits), `subtreeDirty(id) Error!DirtyMask` (aggregate; conservative superset between flushes, exact after a flush), `validate(allocator) Error!void` (O(n) invariant check; allocator used only for scratch, freed before return; handler-context callers pass `app.frameAllocator()`).
- **Iteration:** `iterator() Iterator` yields live ids preorder; `Iterator.next() Error!?NodeId`; any structural mutation invalidates live iterators (`InvalidOperation` on next use). Collect ids first to mutate while walking.
- **State:** slot holds `{kind_tag:u16, payload:?*anyopaque}` and borrowed `text`. No-op rules: `setPayload` with identical `(kind_tag,payload)` dirties nothing and never dirties layout by itself (payload is app data; call `invalidate(id, .{ .layout = true })` if it affects layout). `setText` with an identical slice header (same ptr+len) is an O(1) no-op; a different slice always dirties (`.text` on the node, `.layout` propagated) — byte-equality is the app's pre-check (pattern in TECHNICAL_DESIGN §5). **In-place rule:** mutating text bytes in place and calling `setText` with the same slice is a no-op; the app must call `invalidate(id, .{.text=true})` after in-place edits.
- **Events:** `Event{ target:NodeId, kind:u32, payload:Payload, timestamp_ns:u64 = 0 }`; `Payload` = inline union (`int:i64 | ptr:?*anyopaque | text:[]const u8`), no per-event allocation. `timestamp_ns` is caller-supplied; Core never reads a clock.
  `pub const HandlerFn = *const fn (ctx: ?*anyopaque, event: Event, app: *App) Error!void;`
  `pub fn dispatchNext(app:*App, ctx:?*anyopaque, handler:HandlerFn) Error!DispatchResult` with `DispatchResult = enum{ delivered, dropped_stale, queue_empty }`.
  Semantics: empty queue → `.queue_empty`. Otherwise the head event is **popped first** (at-most-once: a handler error propagates and the event is consumed, never retried), the target generation is validated (stale → `.dropped_stale`, no handler call), the dispatch guard is set (`defer`-cleared on every path), and the handler is invoked exactly once. `enqueue` deliberately does not validate the target (it may be stale by dispatch time; see `dropped_stale`). During dispatch: handlers may `setPayload/setText/setLayoutProps/invalidate/enqueue` (enqueue during dispatch is legal); structural ops, nested `dispatchNext`, `flushLayout`, and `deinit` return/precondition-fail with `ReentrantMutation` (deinit: precondition). No propagation phases in 0.1 (D04).

## 10. Invalidation contract (summary; normative rules in TECHNICAL_DESIGN §7)
`DirtyMask = packed struct(u3){ structure: bool = false, layout: bool = false, text: bool = false }` per node (zero mask = `.{}`; set e.g. `.{ .layout = true }`) + `subtree_dirty` aggregate. Layout-bit propagation maintains "layout-dirty ⇒ ancestors layout-dirty". Aggregate maintenance is monotonic-OR up **all** ancestors on mark (bit-setting may stop at the first already-dirty ancestor; aggregate refresh may not) and exact post-order recompute on flush-clear; between flushes the aggregate is a conservative superset. Clearing occurs only in `flushLayout` (dead slots' bits die with the slot). `flushLayout` also reacts to changed inputs: `App` remembers the last `avail` size and measurer identity (ctx+fn); a change marks the root layout-dirty before flushing — a clean tree with new inputs is never silently kept. Stateful-measurer internal changes require explicit app invalidation (documented precondition).

## 11. Layout contracts (summary; rules in TECHNICAL_DESIGN §8)
Integer milli-pixels (`i32`) throughout 0.1. `LayoutProps{ width:?i32 = null, height:?i32 = null, min_w:i32 = 0, min_h:i32 = 0, max_w:i32 = maxInt(i32), max_h:i32 = maxInt(i32) }` (validity rules: TECHNICAL_DESIGN §8; invalid values → `InvalidOperation`) — `?i32` for width/height because "auto" is a real third state; min/max always have values. `setLayoutProps(id, props)` no-ops on field-wise equality, else dirties `.layout`. `pub fn flushLayout(app:*App, avail:Size, measurer:TextMeasurer) Error!void`. `TextMeasurer{ ctx:?*anyopaque, measure:*const fn(ctx:?*anyopaque, text:[]const u8) Metrics }`, `Metrics{ w:i32, h:i32 }` — the single operation (no separate line-height query; height is `Metrics.h`); `ctx` may be null for stateless measurers. It returns supplied-metric extents only, never shaping. Stateful fakes in tests/examples use a state struct + `.measurer()` accessor (Allocator pattern) defined in test/example code, **not** in the public root.

## 12. Headless guarantees
Core Only needs no display/window/GPU/renderer/system fonts/image decoders/loop/filesystem/network/threads/clock. Proof is three-layered: build graph (zero zon dependencies, `link_libc=false`), source audit (forbidden-import grep with test blocks stripped), link audit (headless-check binary dynamic deps allowlisted on Linux CI). Runtime avoidance alone is never claimed as proof.

## 13. Diagnostics contracts
Stable in 0.1 (allocation-free queries): `liveNodeCount()`, `slotCapacity()`, `queueLen()`, `queueCapacity()`, `scratchCapacity()` (sum of both scratch-buffer capacities), `subtreeDirty(root)` via §9, and a debug counter `flushNodesVisited() u64` = number of nodes whose size/position was processed by the most recent `flushLayout` (0 after an idle or rootless flush; makes the idle-flush O(1) claim testable). Deferred to 0.5: allocation counters (count/bytes/peak/failures, retained-after-delete) as a public product; the mechanism is app-side counting-allocator wrappers per domain (zero cost when unwrapped), already usable by 0.1 tests.
