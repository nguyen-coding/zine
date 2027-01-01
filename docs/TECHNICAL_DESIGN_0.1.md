# Zine 0.1 — TECHNICAL_DESIGN: Core & Headless Architecture

- **Status:** Design specification, revised after Agent G adversarial review. Baseline `main` @ `e66ab6f87d299b93085707d5de6b77b5b92d2e803a079b17ea848c873b5bdf20`.
- Companions: [PRD_0.1](PRD_0.1.md) (scope/acceptance), [CORE_SPEC](CORE_SPEC.md) (normative contracts), [DECISIONS_0.1](DECISIONS_0.1.md) (rationale), [IMPLEMENTATION_PLAN_0.1](IMPLEMENTATION_PLAN_0.1.md) (tasks + experiments E1–E6). Decision IDs refer to DECISIONS_0.1.

## 1. Architecture overview
Zine Core (0.1) is a single-threaded, host-driven, retained element-tree library with explicit allocator injection. The public type is `App`; it owns the one element tree, all node storage, the event ring, invalidation state, and the reference layout pass. The application owns application state and both backing allocators, and supplies text measurement, event handlers, and the removal hook. There is no clock, loop, thread, window, renderer, or font in Core.

```
application ──> App ──> slot array (nodes)          [persistent allocator]
     │            ├── event ring queue               [persistent, fixed capacity]
     │            ├── reference layout flush         [injected TextMeasurer]
     │            └── frame arena (app callbacks)    [frame_backing allocator]
     └── handlers / removal hook / measurer (app-supplied callbacks)
```

## 2. Dependency graph
```
std (allowlisted parts only)
 ├─ core/id.zig
 ├─ core/metrics.zig
 ├─ core/event.zig        (depends: id)
 ├─ core/storage.zig      (depends: id; internal)
 ├─ core/tree.zig         (depends: id, storage, event)  → provides App
 └─ core/layout.zig       (depends: tree, metrics)
src/root.zig re-exports public modules depth-1 (D13)
```
No cycles. Future platform/renderer/text modules (0.2+) depend on Core, never the reverse, and enter the build only behind default-off options.

## 3. Element tree design (D01)
**Storage:** one growable generational slot array (unmanaged `std.ArrayList(Slot)`) + intrusive freelist through dead slots. **Topology:** intrusive doubly-linked sibling lists (`parent/first_child/last_child/prev_sibling/next_sibling` as `u32` indices, `NONE=maxInt(u32)`), `child_count`. Estimated slot ≈112 B (LayoutProps 32 B with two `?i32` at 8 B each; MEDIUM confidence — G-probed sketch; exact @sizeOf measured in T1) → 50k live ≈5.6 MB, ≤8.4 MB at 1.5× capacity.

**Hard rules:** (1) never cache `*Slot` across allocation/callback; (2) grow-before-link; (3) all traversals iterative; (4) order = sibling-list (preorder) order.

**Invariants** (checked by `App.validate(allocator)`): exactly one root iff root set; alive node has `parent==NONE` iff it is the root (sole exception: the detached subtree root *during removal hooks*, §6 matrix — hooks must not call `validate`); every alive non-root node appears exactly once in its parent's list; `first_child==NONE ⇔ last_child==NONE ⇔ child_count==0`; `child_count` equals actual list length; `first.prev_sibling==NONE`, `last.next_sibling==NONE`, prev/next mutually consistent; every dead non-retired slot is on the freelist exactly once; retired slots (§4) are on no freelist and never reused; dead slots have cleared links/dirty/payload.
**`validate()` algorithm (O(n)):** one iterative preorder walk carrying the expected parent (bidirectionality + uniqueness via a visited-stamp scratch allocated through the passed allocator and freed before return; no per-node ancestor walks; final visited count must equal `liveNodeCount`, catching unreachable alive nodes). Empty App (no root) validates vacuously.

**Operations:** insert O(1); remove-subtree two-phase (collect preorder into scratch — failure ⇒ untouched — detach, then children-before-parents hook walk, then free slots); `removeSubtree(root)` is legal and empties the App (re-`createRoot` then allowed); reparent: same-parent = documented no-op success; cycle (new parent inside moved subtree) or moving the root ⇒ `InvalidOperation`; self-reparent ⇒ `InvalidOperation`. No promote-on-delete.

## 4. Generational IDs (D02)
`NodeId = packed struct(u64){index:u24, generation:u40}`. Slot stores `generation` = the generation to issue **next**, initialized to 1. Allocation issues `id.generation = slot.generation`; freeing increments it. The maximum issuable generation is `2^40−1`; incremented-to `2^40` is the permanent **retired** sentinel (slot excluded from the freelist forever — wrapping would resurrect stale ids, ABA). Zero id = null and is never valid. `Config.max_nodes` caps **slot-array length** (live + dead + retired), default 65536, ceiling `0xFF_FFFF` (`OutOfNodes` beyond). For overflow testing, storage is private-comptime-parameterized over generation width (tests instantiate a 2-bit variant; the public type stays u24/u40).

## 5. State system (D03)
App state lives outside Core; slots carry `{kind_tag:u16, payload:?*anyopaque}` + borrowed `text`. No-op rules (exact): `setPayload` with identical `(kind_tag,payload)` does nothing and *never* dirties layout by itself — payloads are app data; if a payload affects layout the app calls `invalidate(id, .layout)`. `setText` with an identical slice header (ptr+len) is an O(1) no-op; a different slice always dirties (`.text` on node, `.layout` propagated) even if bytes are equal — byte equality is the app's pre-check, costing O(len) app-side:

```zig
if (!std.mem.eql(u8, old_text, new_text)) {
    node_text = try app_alloc.dupe(u8, new_text);
    try app.setText(id, node_text);
}
```

**In-place rule:** editing text bytes in place then calling `setText` with the same slice is a no-op; after in-place edits the app must call `invalidate(id, .{.text=true})` explicitly. No notifications during mutation (pull model); batching = mutations between flushes, coalesced by dirty bits; no transactions in 0.1.

## 6. Event system (D04, D05) — frozen contract
`Event{target, kind:u32, payload, timestamp_ns:u64 = 0}`; `Payload` inline union (`int:i64 | ptr:?*anyopaque | text:[]const u8`), no per-event allocation; borrowed ptr/text valid until the event is popped. Ring: fixed capacity (default 256), `enqueue` → `QueueFull` without mutating the queue. `timestamp_ns` is caller-supplied; Core reads no clock (D12).

**Dispatch (targeted only):**
```zig
pub const HandlerFn = *const fn (ctx: ?*anyopaque, event: Event, app: *App) Error!void;
pub fn dispatchNext(app: *App, ctx: ?*anyopaque, handler: HandlerFn) Error!DispatchResult;
pub const DispatchResult = enum { delivered, dropped_stale, queue_empty };
```
Frozen semantics: empty queue → `.queue_empty`. Otherwise pop the head event **first** (at-most-once: handler errors propagate and the event is consumed), validate target generation (stale → `.dropped_stale`, no call), set dispatch guard, invoke handler once, clear guard via `defer` on every path (including handler error return). Handler routing by target/kind is app logic; Core owns no registry/hash map.

**Reentrancy matrix** (normative):
| Callback | May call | Must not call (→ `ReentrantMutation` where an error is returnable; precondition/assert otherwise) |
|---|---|---|
| Handler (during dispatch) | `setPayload/setText/setLayoutProps/invalidate/enqueue/rect/dirty/validate` (validate's allocator: `app.frameAllocator()`) | insert/remove/reparent, nested `dispatchNext`, `flushLayout`, `deinit` |
| Removal hook (during delete/deinit) | nothing on `App` (notification-only; may free app state) | any `App` method |
| Measurer (during flush) | nothing on `App` | any `App` method |
Mechanics: `dispatch_depth` and `flush_depth` counters in `App`; guarded methods check-and-return `ReentrantMutation`. The measurer is infallible in 0.1 (returns `Metrics` by value). Hook-time tree state: during removal hooks the detached subtree is internally intact with its root's parent cleared; `validate()` must not be called from hooks (§3 exception). Enqueue during dispatch is legal (does not touch the tree).

## 7. Invalidation system (D06, D07)
`DirtyMask = packed struct(u3){structure, layout, text}` per node + monotonic `subtree_dirty` aggregate. **Marking** (`invalidate(id, mask)` — the single entry point all mutations funnel through):

```text
mark(id, mask):
  node.dirty |= mask
  node.subtree_dirty |= mask
  for each ancestor a of id:            // aggregate refresh NEVER stops early
      a.subtree_dirty |= mask
      if mask.layout and not a.dirty.layout: a.dirty.layout = true
      // layout BIT may stop at first already-dirty ancestor; aggregate refresh above never stops
  // detach (remove/reparent): no aggregate fixup; aggregates stay a conservative superset until flush
```

Precise rule: layout-*bit* setting may stop at the first ancestor already layout-dirty (its ancestors are already marked by the invariant). Aggregate OR-refresh must visit **every** ancestor (reparent counterexample: A→B under common root R — B-side bit walk stops at R, but R's aggregate still needs the new structure bit; the refresh loop above therefore never stops). Invariant between flushes: own `dirty` bits are exact; `subtree_dirty` is a **superset** of the true descendant OR (stale bits possible after detach/reparent). **Clearing** (`flushLayout`): after a successful pass, recompute aggregates exactly bottom-up over visited nodes (`subtree = own | OR(children.subtree)`), then clear own bits on visited nodes. Idle check: root aggregate == 0 **and** inputs unchanged (§8) ⇒ O(1) return.

| Mutation | Node bits | Ancestors |
|---|---|---|
| `setText` (different slice) | text+layout | layout |
| `setText`/`setPayload`/`setLayoutProps` (identical) | — | — |
| `setPayload` (different) | — (app invalidates explicitly if layout-relevant) | — |
| `setLayoutProps` (different) | layout | layout |
| insert child under P | P: structure+layout; new node: structure+layout | layout |
| remove subtree from P | P: structure+layout (bits of removed slots die with them) | layout |
| reparent N: A→B | A,B: structure+layout; N: layout | layout on both paths |
| explicit `invalidate(id, m)` | m on id (+layout ancestors if m.layout) | per bits |

Worst cases: 50k-deep chain leaf change O(depth) mark + O(depth) flush (iterative; batch repeats ~free via bit-stop); broad root insert O(siblings) position assignment (inherent), clean subtrees pruned by aggregate. Paint/hit/semantics deferred (D06/U5): the 0.0.1 ARCHITECTURE.md six-domain text is superseded for 0.1 by this section (T0 annotates it).

## 8. Layout contracts (D08, D09)
Integer milli-pixels (`i32`): `Size{w,h}`, `Rect{x,y,w,h}` (parent coords, origin top-left, y down), `LayoutProps{width,height:?i32, min_w,min_h:i32=0, max_w,max_h:i32=maxInt(i32)}`. `?i32` for width/height (auto is a third state); min/max always valued. Validity: mins >= 0, min <= max per axis, explicit width/height >= 0 when set; `avail` components likewise >= 0. Violations return `error.InvalidOperation` from `setLayoutProps`/`flushLayout` (never silently clamped, never UB). All accumulation widens to `i64`, clamps, narrows (Zig 0.17.1 has no `@addSat`).
`TextMeasurer{ctx:?*anyopaque, measure:fn(ctx,text)Metrics}` — one operation; `ctx` may be null; returns supplied-metric extents, **not** shaping. Stateful fakes: state struct + `.measurer()` accessor in test/example code (never in the public root).
**Flush inputs:** `flushLayout` on a rootless App is a successful no-op (inputs are still recorded). `flushLayout(app, avail, measurer)`; App remembers last `avail` + measurer identity (ctx ptr + fn ptr). Changed inputs mark root `.layout` before flushing (clean-tree resize is never ignored). A stateful measurer whose internal values changed requires explicit app invalidation (precondition, documented).
**Reference layout (vertical stack):** sizes bottom-up over dirty paths, positions top-down. Text is measured only on **leaf** nodes (child_count==0); a node with children ignores its text in the reference layout (defined behaviour). Desired width: explicit `props.width` ?? content width (leaf: `Metrics.w`; box: max child desired width; empty box: 0). Final width: `w = clamp(desired, min_w, max_w)`; then if `w > parent_w` and `parent_w >= min_w`, `w = parent_w` (min_w wins over parent clamp — overflow documented). Desired height: explicit ?? content height (leaf `Metrics.h`; box: sum of child final heights; empty: 0), clamped by min/max height (no parent clamp; children of an explicitly-sized box may overflow its bottom — defined). Empty text measures through the measurer like any text (fakes return one line height). Children stack at parent's x, cumulative y. The root treats `avail` as its parent size in **both** axes (same min-wins clamp); non-root heights have no parent clamp. Overflow saturates, never wraps. **Atomicity:** capacity reservation for the layout stack (bound: liveNodeCount entries, one per node maximum) is the first fallible step; the pass itself allocates nothing and cannot fail midway, so prior rects survive any error.
**Worked example:** monospace fake (advance 10_000 milli-px/char, height 20_000), label text `"updated"` (7 chars) under root, `avail` 800_000×600_000 ⇒ label rect `x=0,y=0,w=70_000,h=20_000`; root rect identical. (§16 publishes the runnable form.)

## 9. Allocator & memory strategy (D10)
Two injected allocators: `persistent` (slots, ring, scratch) and `frame_backing` (wrapped in a Core-owned `ArenaAllocator`). Accessors: `app.frameAllocator() Allocator` (valid for app callbacks) and `app.resetFrame() bool` (forwards `arena.reset(.retain_with_limit(config.frame_arena_limit))`; host calls it at frame end after dispatch+flush). Core paths allocate nothing from the arena in 0.1 (U7); growth is grow-on-demand ~1.5× (unmanaged lists), scratch grow-to-high-water retained, `reserveNodes(n)` pre-growth. Fail-operation vs fail-flush split per CORE_SPEC §7.
**Steady-state measurement (normative definition):** a claim has the form *"zero Zine-owned heap allocations during MEASURE-N static frames on workload W, after WARMUP"*, counted per domain through app-installed counting wrappers. Counted: every alloc/resize/remap through Zine's injected allocators in {persistent Zine, node storage, queue, scratch, arena backing}. Excluded (must be listed with any claim): build-phase growth; app-owned allocations outside wrappers; test-harness/`std.testing` activity; allocator-internal metadata (in RSS, not Zine-owned bytes); mutations/text changes/cache misses (absent by definition in the static workload); app-layer logging. WARMUP allocations are published alongside, never hidden inside "zero".

## 10. Headless execution model
Host-driven, single-threaded values-only core; events are data. Proof layers (impl T7): empty zon dependencies + `link_libc=false`; CI grep audit over `src/core` with colocated test blocks stripped (std/`std.debug` allowed inside tests only); Linux `ldd`/`nm -D -u` allowlist on a default-built `zine_headless_check` binary; poisoned-env test run. Zig 0.17.1 facts relied on (probe-verified; research report): 4-field `Allocator.VTable`; unmanaged `ArrayList`; `ArenaAllocator` reset modes (`reset` returns `bool`); `checkAllAllocationFailures` (mind the `realloc` bypass when resize/remap are forced to fail); one-level `refAllDecls`, no `refAllDeclsRecursive`; no `std.SegmentedList`; no clocks in `std.time` (`std.Io` clocks forbidden in Core).

## 11. Testing architecture
Colocated tests per module + `src/tests/scenarios.zig`; root test block explicitly imports every core file + `refAllDecls(@This())` (D13). CI test-count floor: T7 first probes the actual 0.17.1 runner summary format on Linux, records the baseline count as a literal in `ci.yml`, and fails if a later run reports fewer tests (mechanism pinned down in T7, not assumed here). Services: `std.testing.allocator`, failing/counting wrappers, fake measurers (§8), literal event scripts (no golden files). `validate()` (O(n), §3) runs after mutations in scenario tests; T8 adds a **model oracle** (test-side shadow tree computing expected dirty sets and a naive recompute-all rect oracle) so invalidation/layout false negatives are caught, not just structural ones. Categories/invariants (identity, tree, state, events, invalidation, layout, memory, headless) per PRD scenarios 1–4 and IMPLEMENTATION_PLAN tasks; exhaustive failure injection only on small trees (≤64 nodes).

## 12. Benchmark architecture (impl phase; no 0.1 claims)
Workloads: empty App; 1k/10k/50k chain/broad/balanced; churn; sparse/no-op updates; invalidation visit counts (via `flushNodesVisited`, §CORE_SPEC §13); event throughput; fake-metric layout; lifecycle; retention. Experiments **E1–E6 are specified in IMPLEMENTATION_PLAN_0.1 §Experiments**. Protocol: pinned Zig 0.17.1, recorded hardware/OS/mode, warmup, raw results published; E1's 1M-node runs are bounded local experiments, not CI steps (i5-U time budget).

## 13. Build & dependency decisions (impl phase; unchanged now)
Keep one root module, zero zon dependencies, single-job CI, SHA-256 checkout, Zig 0.17.1. Impl-phase changes (separate reviewed PRs): `src/core/` depth-1 files, `link_libc=false`, fmt widened to `src/`, `zine_headless_check` exe + audits in the existing single job (PR-triggered CI already gives every design/impl PR Linux evidence; no trigger change needed), bench exe target (not part of `zig build test`). No new dependencies; licensing impact none.

## 14. Performance risks & correctness/security considerations
Sibling-rewiring bugs (validate + model-oracle fuzz); conservative aggregates causing extra flush visits (bounded, exact after flush); slot realloc transient peaks (measured, T6); arena escaped slices (caller discipline + reset contract; no ASan assumption in 0.1). Correctness: validate-before-mutate, saturating layout math, iterative traversals, reserve-first atomicity. Security: Core parses no untrusted input in 0.1; no FFI surface; app-supplied sizes saturate or error, never wrap (ReleaseFast-safe).

## 15. Implementation sequencing
T0 doc truth-up → T1 id+storage → T2 tree ops+validate → T3 invalidation+queries → T4 events+dispatch → T5 metrics+reference layout → T6 memory hardening → T7 headless build/CI proof → T8 scenario/oracle completion → T9 example+experiments → T10 freeze review. Detail in IMPLEMENTATION_PLAN_0.1.

## 16. Public API example (specification example, Zig 0.17.1 syntax; contracts stable, details evolvable until T10)

```zig
const std = @import("std");
const zine = @import("zine");

const Label = struct { text: []u8 };
const Counter = struct { n: u32 = 0 };

// Removal hook: free per-node app state for kind 1. ctx = *std.mem.Allocator.
fn onRemoved(ctx: ?*anyopaque, id: zine.NodeId, kind: u16, payload: ?*anyopaque) void {
    _ = id;
    if (kind == 1 and payload != null) {
        const alloc: *std.mem.Allocator = @ptrCast(@alignCast(ctx.?));
        const label: *Label = @ptrCast(@alignCast(payload.?));
        alloc.free(label.text);
        alloc.destroy(label);
    }
}

// Handler: ctx = *HandlerCtx. Dupes the new text via the persistent allocator,
 // frees the old text, then relabels — no borrowed literal ever reaches the hook.
const HandlerCtx = struct { counter: Counter, alloc: std.mem.Allocator };
fn onEvent(ctx: ?*anyopaque, event: zine.Event, app: *zine.App) zine.Error!void {
    const hctx: *HandlerCtx = @ptrCast(@alignCast(ctx.?));
    if (event.kind == 1 and event.payload == .ptr) {
        const label: *Label = @ptrCast(@alignCast(event.payload.ptr.?));
        const new_text = try hctx.alloc.dupe(u8, "updated");
        hctx.alloc.free(label.text);
        label.text = new_text;
        try app.setText(event.target, label.text);
        hctx.counter.n += 1;
    }
}

// Deterministic fake measurer (test/example code, not public API).
const Monospace = struct {
    advance: i32 = 10_000, // milli-px per byte (ASCII fakes only)
    height: i32 = 20_000,
    pub fn measurer(self: *Monospace) zine.TextMeasurer {
        return .{ .ctx = self, .measure = measureFn };
    }
    fn measureFn(ctx: ?*anyopaque, text: []const u8) zine.Metrics {
        const self: *Monospace = @ptrCast(@alignCast(ctx.?));
        const w64: i64 = @as(i64, @intCast(text.len)) * @as(i64, self.advance);
        return .{ .w = @intCast(@min(w64, std.math.maxInt(i32))), .h = self.height };
    }
};

pub fn main() !void {
    var gpa_state = std.heap.DebugAllocator(.{}){};
    defer _ = gpa_state.deinit();
    const persistent = gpa_state.allocator();
    var frame_buf: [64 * 1024]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&frame_buf);

    const alloc_copy = persistent;
    var app = try zine.App.init(persistent, fba.allocator(), .{
        .on_node_removed = onRemoved,
        .hook_ctx = &alloc_copy,
    });
    defer app.deinit(); // hook frees the label (kind 1) — leak-free teardown

    const root = try app.createRoot();
    const label_node = try app.insertChild(root, .append);
    const label = try persistent.create(Label);
    label.* = .{ .text = try persistent.dupe(u8, "hello") };
    try app.setPayload(label_node, 1, label);
    try app.setText(label_node, label.text); // "hello", 5 chars

    try app.enqueue(.{ .target = label_node, .kind = 1, .payload = .{ .ptr = label } });
    const alloc_copy2 = persistent;
    var hctx = HandlerCtx{ .counter = .{}, .alloc = alloc_copy2 };
    std.debug.assert(try app.dispatchNext(&hctx, onEvent) == .delivered);
    // handler set text "updated": label dirty(text+layout), root dirty(layout)

    var mono = Monospace{};
    try app.flushLayout(.{ .w = 800_000, .h = 600_000 }, mono.measurer());
    const rect = try app.rect(label_node);
    std.debug.print("label rect: {d}x{d} at {d},{d}\n", .{ rect.w, rect.h, rect.x, rect.y });
    // Expected: label rect: 70000x20000 at 0,0   ("updated" = 7 chars x 10_000)
    std.debug.assert(hctx.counter.n == 1);
    _ = app.resetFrame();
}
```
