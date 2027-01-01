# Zine 0.1 — DECISIONS: Architecture Decision Records

Baseline `main` @ `e66ab6f87d299b93085707d5de6b77b5b92d2e803a079b17ea848c873b5bdf20`. Each finalized decision states context, requirement, alternatives, evidence, decision, consequences, risks, and reconsideration criteria. Unresolved items are listed separately (§Unresolved) and are **not** disguised as finalized.

## D01 — Retained slotmap tree (storage + intrusive sibling list)
- **Context/Requirement:** durable node identity without raw pointers (AGENTS.md); localized mutation; 1k–50k+ nodes; deterministic traversal; explicit memory.
- **Alternatives:** (a) arena pointer tree; (b) append-only slot tombstones; (c) chunked slab slots; (d) per-parent `ArrayList(u32)` children; (e) **slotmap + freelist + intrusive sibling DLL** (chosen).
- **Evidence:** pointer tree gives no stale detection and forces an id→pointer map anyway; append-only leaks under churn; per-parent vectors add one allocation per parent (violates no-hidden-allocation) and O(siblings) insert/delete; slab gives stable `*Slot` at highest code cost. Research: GPUI retains entity state outside ephemeral trees; Dioxus slab ids *without* generations are documented by its own authors as reusable-after-removal (ABA-unsafe) — see research report.
- **Decision:** (e). One growable slot array; `u32` index links; hard rule: no cached `*Slot` across allocation/callback.
- **Consequences:** O(1) insert/delete/reparent; one contiguous diagnosable store; realloc pointer-invalidation discipline required internally.
- **Risks:** sibling-rewiring bugs; LIFO freelist locality unknown (U2).
- **Reconsider if:** experiment E1 shows realloc/copy cost or pointer discipline dominating at 1M nodes → chunked slab (U3), NodeId/links unchanged.

## D02 — NodeId: packed u64 (index u24, generation u40), saturate-and-retire
- **Alternatives:** 16/16 (reject: wraps in seconds under churn), 20/44, **24/40**, 32/32 (index space unreachable on 8 GB; generation wraps in days at extreme reuse).
- **Evidence:** PERFORMANCE.md scales (1k/10k/50k) + 1M stress assumption; generation-wrap arithmetic summarized in TECHNICAL_DESIGN §4 (40-bit generation at 10^5 reuses/s of one slot reaches retirement only after ~127 days). Generation 0 reserved so zero id = null.
- **Decision:** 24/40 packed; on generation overflow the slot retires permanently; `max_nodes` config (default 65536) caps slot-array length with `error.OutOfNodes`.
- **Consequences:** wrap-ABA impossible in practice; retirement path test-only (comptime-shrunk generation width test, E3).
- **Risks:** none material at 40 bits (~127 days of continuous reuse of *one* slot at 100k/s before retirement even becomes possible).
- **Reconsider if:** a future persistent-serialization requirement needs wider index (pre-1.0 break acceptable).

## D03 — Caller-owned state via opaque payload + removal hook (no reactivity)
- **Alternatives:** typed union payload in slot; Core-managed `NodeId→state` map; signals/computed graph with automatic tracking.
- **Evidence:** AGENTS.md explicit ownership; GPUI's entity-outside-tree model is the mature precedent; signals require dependency tracking/scheduling/glitch rules — a framework inside the framework, contradicted by "explicit and auditable dependencies" (TECHNICAL_DESIGN §7) and unvalidatable in 0.1 scope.
- **Decision:** slot holds `{kind_tag:u16, payload:?*anyopaque}` + borrowed text; app state lives outside; `onNodeRemoved` hook (children-before-parents) frees app state; tree-level no-op on identical `(kind_tag,payload)` and identical text slice headers; deep byte equality is app-side.
- **Consequences:** Core stays generic over app types; removal cleanup is exact; two-phase delete required.
- **Risks:** external-map ergonomics assumption (U8).
- **Reconsider if:** the T9 example shows material friction → tree-parallel payload array fallback (still no signals without separate evidence).

## D04 — Targeted event dispatch only; propagation phases deferred
- **Alternatives:** bubble-only now (snapshot path); capture+bubble; targeted-only (chosen).
- **Evidence:** no input/hit-testing/focus exists in 0.1 to propagate *to*; GPUI capture/bubble serves real pointer/keyboard semantics (0.2+ concern). Product scope freeze (PRD FR-5).
- **Decision:** host enqueues; `dispatchNext(ctx, handler)` (frozen signature in CORE_SPEC §9: pop-first, at-most-once, `DispatchResult{delivered, dropped_stale, queue_empty}`) validates target generation and invokes one host callback. Evolution path documented: precomputed validated ancestor snapshot enables bubble later without guard redesign. *(Amended after Agent G review: handler/error/pop semantics frozen in TECHNICAL_DESIGN §6.)*
- **Consequences:** smallest event surface that proves queue+delivery+stale handling.
- **Risks:** 0.2 may need path snapshot sooner — mechanism already specified (§6 TECHNICAL_DESIGN).
- **Reconsider if:** 0.2 input design requires propagation (U4).

## D05 — No structural mutation during dispatch (`error.ReentrantMutation`)
- **Alternatives:** deferred-op queue applied after dispatch; live traversal; allow mutation with snapshot-only protection.
- **Evidence:** live traversal can follow freed/reused slots; deferred queues add revalidation/drop semantics that need a real consumer to validate (none in 0.1 — there is no core event loop).
- **Decision:** handlers may write payloads/setText/setLayoutProps/invalidate/enqueue; insert/delete/reparent, nested dispatch, and flush during dispatch return `error.ReentrantMutation` (guard cleared via `defer` on all paths). Removal-hook and measurer callbacks may call no `App` methods at all. Host applies structure between events. *(Amended after Agent G review: full reentrancy matrix in TECHNICAL_DESIGN §6.)*
- **Consequences:** dispatch is deterministic and simple; hostile-handler tests (E4) pin the behaviour.
- **Risks:** app ergonomics if handlers commonly spawn structure — host-side sequencing is idiomatic in the example.
- **Reconsider if:** a real 0.2 input handler proves deferred ops necessary (revalidate-at-apply, stale ops dropped+reported).

## D06 — Three active dirty domains (structure/layout/text); paint/hit/semantics deferred
- **Alternatives:** define all six ARCHITECTURE.md domains now with flush semantics; three now (chosen).
- **Evidence:** paint/hit-test/semantics have no consumer in Core Only; bits cleared without a consumer would be dishonest state; a pre-1.0 mask can gain bits when the first consumer (0.2 hit-testing / renderer) lands.
- **Decision:** `DirtyMask = packed struct(u3)`; propagation rules for the three domains normative in TECHNICAL_DESIGN §7. The six-domain text in 0.0.1 ARCHITECTURE.md is superseded for 0.1 accordingly (T0 annotates it).
- **Consequences:** honest 0.1 behaviour; documented evolution cost = mask widening.
- **Risks:** churn if 0.2 needs domains during 0.1 stabilization — accepted, governed by U5 trigger.
- **Reconsider if:** first consumer lands (0.2 hit test or display list).

## D07 — Eager ancestor propagation + `subtree_dirty` aggregate; tree edges are the dependency graph
- **Alternatives:** lazy pull recomputation; observer/dependency-graph engine; full recompute.
- **Evidence:** the explicit/auditable-dependency requirement (no dependency engine) is normative in TECHNICAL_DESIGN §7; eager marking with stop-at-first-dirty (bits only — aggregate refresh never stops) is O(depth) worst, ~O(1) amortized in batches; aggregate gives O(1) idle flush (PERFORMANCE.md "no idle redraw" target analogue).
- **Decision:** as in TECHNICAL_DESIGN §7 (single `invalidate` entry point; post-order clear/recompute).
- **Consequences:** no dependency storage to go stale; deletion cleanup free.
- **Risks:** `subtree_dirty` false positives after partial clears — bounded by recompute contract, pinned by exact-mask tests + E2 visit accounting.
- **Reconsider if:** E2 shows visit counts dominated by false-positive subtrees in representative workloads.

## D08 — Integer milli-pixel geometry
- **Alternatives:** f32 pixels; f64.
- **Evidence:** probe-verified float determinism hazards (comptime vs runtime folding differs; cross-platform contraction risk); layout in 0.1 is contract-proving, and milli-px i32 leaves ~2000 px range at 1/1000 precision with saturating arithmetic.
- **Decision:** all layout types (`Size/Rect/LayoutProps/Metrics`) are i32 milli-pixels in 0.1; conversions happen at future backend boundaries.
- **Consequences:** bit-identical rects Windows/Linux; golden tests use exact equality.
- **Risks:** future text engine wanting sub-milli precision (U10) — boundary conversion absorbs it.
- **Reconsider if:** 0.3 text design demonstrates a precision requirement milli-px cannot meet.

## D09 — One reference layout (vertical stack); no general solver in 0.1
- **Alternatives:** flex subset now; constraints-only with no layout pass.
- **Evidence:** constraints without a pass are unproven placeholders (forbidden by AGENTS.md); Rune/GPUI full solvers (own SoA engine / Taffy) are far beyond 0.1 evidence needs; egui's simple placer shows a trivial stacker suffices to prove contracts.
- **Decision:** bottom-up intrinsic sizes + top-down vertical stacking, dirty-path only (TECHNICAL_DESIGN §8).
- **Consequences:** contract (types, measurer, flush, dirty interplay) is exercised end-to-end; solver choice deferred with data.
- **Risks:** stacker semantics may not generalize — accepted; types are solver-neutral.
- **Reconsider if:** always, in 0.2+ — solver selection gets its own decision record with E-workloads.

## D10 — Two injected allocators; grow-before-link; fixed event ring
- **Alternatives:** single allocator; per-subsystem allocators; grow-on-enqueue queue.
- **Evidence:** std 0.17.1 direction (unmanaged lists, allocator-as-vtable); split persistent/frame enables bulk reset and per-domain measurement (single-allocator mixing makes steady-state claims unmeasurable); grow-before-link gives fail-operation atomicity, exercised via `checkAllAllocationFailures` probes.
- **Decision:** `App.init(persistent, frame_backing, config)`; frame arena internally wrapped and exposed via `App.frameAllocator()` + `App.resetFrame()` (`.retain_with_limit(config.frame_arena_limit)`, called by the host at frame end); ring fixed-capacity (`error.QueueFull`); scratch grow-to-high-water persistent. Core paths allocate nothing from the arena in 0.1 (app-callback domain, U7). *(Amended after Agent G review: accessor/reset API specified — an unreachable allocator was rejected.)*
- **Consequences:** one extra init parameter buys domain attribution and reset safety.
- **Risks:** arena escaped-slice misuse is review-enforced in 0.1 (honest limit).
- **Reconsider if:** measurements show arena unused even by apps → deprecate to single allocator before 1.0 (U7).

## D11 — Vtable `TextMeasurer` (runtime interface), not comptime generics
- **Alternatives:** `layout(comptime M)` generics.
- **Evidence:** generics infect every public type with the measurer type and force API break when the 0.3 shaping backend lands; vtable costs one indirect call per measurement (cached widths; steady state is cache hits). GPUI's `PlatformTextSystem` trait is the same shape.
- **Decision:** `{ctx, vtable}` interface mirroring `std.mem.Allocator`; generics allowed only in private helpers if profiling later demands.
- **Consequences:** stable API across measurer implementations; deterministic fakes trivial.
- **Risks:** indirect-call cost — accepted, measurable in E-benchmarks.
- **Reconsider if:** profiling shows measurer dispatch dominating layout (it measures once per text run by design).

## D12 — No clock, loop, thread, or global state in Core; host-driven
- **Evidence:** `std.time` in 0.17.1 has no clocks (probe); real time requires `std.Io` (platform runtime) — importing it would break the headless graph. A caller-supplied `timestamp_ns` value cannot secretly read time and is trivially fakeable.
- **Decision:** Core exposes no tick/clock service; events may carry caller timestamps; host drives dispatch/flush.
- **Consequences:** determinism by construction; no scheduling semantics to validate in 0.1.
- **Risks:** animation/scheduling (later milestones) will need a host tick contract — values-in, values-out extends naturally.
- **Reconsider if:** 0.2+ introduces a frame clock owned by the platform layer (still outside Core).

## D13 — Depth-1 root re-exports + explicit test references
- **Evidence:** probe-verified on Zig 0.17.1: pub re-export alone silently skips child tests (1/1 instead of 3/3); `refAllDecls` is one-level; `refAllDeclsRecursive` does not exist in 0.17.1.
- **Decision:** `root.zig` re-exports each public core module directly; root test block explicitly imports every core file AND calls `refAllDecls(@This())`; CI asserts a recorded test-count floor.
- **Consequences:** forgotten test files fail loudly instead of silently.
- **Risks:** root churn as modules are added — bounded, mechanical.
- **Reconsider if:** Zig gains verified transitive discovery (re-probe at upgrade time).

## D14 — Diagnostics: capacity queries in 0.1; allocation counters deferred to app wrappers / 0.5
- **Alternatives:** built-in counting wrappers always on; public stats API in 0.1.
- **Evidence:** wrapper-in-chain only when the app installs it is the only near-zero-cost-when-unused design (init-time selection, no hot-path branch); roadmap already places diagnostics product in 0.5; MEMORY_MODEL diagnostics are explicitly *future*.
- **Decision:** 0.1 ships allocation-free capacity/occupancy queries; counter design (per-domain structs, arena-backing accounting caveat) specified in research/impl docs; tests count via app-supplied wrappers.
- **Consequences:** measurement capability exists from day one; no frozen premature stats API.
- **Risks:** counter shapes may evolve — acceptable pre-1.0, tracked as U6.
- **Reconsider if:** 0.5 inspector design freezes the public surface.

## Unresolved questions (not finalized)

- **U1 Exact `Slot` size/packing.** Estimate ≈112 B (MEDIUM confidence; LayoutProps `?i32` fields are 8 B each). Validation: T1 `@sizeOf` print/exact type assertion + E1 shoot-out; packing may split hot/cold fields.
- **U2 Freelist policy (LIFO vs FIFO) locality.** Validation: E1 at 50k/1M churn workloads.
- **U3 Slab fallback trigger.** Validation: E1 realloc-cost measurements at 1M; threshold set from data, not now.
- **U4 Bubble/capture dispatch.** Blocked on: 0.2 input/hit-test design. Snapshot-path mechanism pre-specified.
- **U5 Paint/hit-test/semantics dirty domains.** Blocked on: first consumer (0.2 renderer/hit-testing).
- **U6 Public diagnostics API shape.** Blocked on: 0.5.
- **U7 Frame-arena core usage.** Currently app-callback domain only; validation: T9 example usage + measurement; possible simplification to one allocator pre-1.0.
- **U8 External app-state ergonomics.** Validation: T9 example; fallback = tree-parallel payload array (D03).
- **U9 "Rune" referent in existing docs.** Research found no Zig Rune GUI framework; `anomalyco/rune` is Rust (see research report). Existing docs naming Rune as a study reference are ambiguous — clarify referent in a future docs edit; no 0.1 contract depends on it.
- **U10 Sub-milli-pixel precision need.** Blocked on: 0.3 text engine requirements.
