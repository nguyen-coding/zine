# Zine 0.1 — PRD: Core & Headless

- **Status:** Design specification (design-only phase). No implementation in this milestone phase.
- **Milestone:** 0.1 — Core & Headless
- **Baseline:** `main` @ `e66ab6f87d299b93085707d5de6b77b5b92d2e803a079b17ea848c873b5bdf20`
- **Design branch:** `design/0.1-core-headless`
- **Toolchain:** Zig 0.17.1 (pinned). Companion documents: [CORE_SPEC](CORE_SPEC.md), [TECHNICAL_DESIGN_0.1](TECHNICAL_DESIGN_0.1.md), [DECISIONS_0.1](DECISIONS_0.1.md), [IMPLEMENTATION_PLAN_0.1](IMPLEMENTATION_PLAN_0.1.md), [research report](research/0.1-architecture-research.md).

## Executive summary

0.1 proves exactly one claim: a Zig-native retained element tree can be **built, mutated, receive generic events, invalidate locally, and be laid out against injected text metrics — headless, deterministically, under explicit allocator ownership, with no window, GPU, renderer, or system-font dependency**. Anything not observable in that sentence is out of scope. The output of 0.1 is a proven contract surface (public API + tests + one headless example) that 0.2 (Desktop Foundation) can build on without redesign.

## Product goals

1. Prove generational identity, tree mutation, state-by-payload, generic events, localized invalidation, and layout contracts as working, tested code — not placeholder modules.
2. Make every allocation attributable: documented owner, lifetime, growth policy, and failure path; application supplies allocators.
3. Make Core Only verifiable: dependency graph and link result demonstrate no graphics stack, not merely unused code paths.
4. Keep the milestone feasible on the 8 GB baseline (single-job builds, no heavyweight targets).

## User types

| User | Job in 0.1 | Success looks like |
|---|---|---|
| Framework contributor (primary) | Build/test core logic headless on Windows dev box and Linux CI | Deterministic `zig build test`; failures point at a contract, not fonts/display |
| Future app developer evaluating fit (secondary) | Read the example + tests as the executable spec of where 0.2 attaches | Can answer: where does state live, what does a mutation cost, who allocates |
| Explicitly not users | End users, widget consumers, performance comparers | No window/controls; no quotable performance claims |

## User scenarios (headless, observable)

1. **Form-like tree, text change.** Build root with labelled rows using fake metrics (char advance 10 px, line height 20 px). Expect exact rects; changing one label's text dirties only that node's layout path plus contract-defined ancestors — never an unrelated sibling subtree; relayout is repeatable bit-for-bit.
2. **Removal and stale handle.** Remove a subtree, create a new node, then use the old `NodeId`. Expect new id ≠ old id; old-id operations return `error.InvalidNodeId` (no crash, no aliasing); surviving siblings keep valid ids and rects.
3. **Event-driven counter.** Dispatch a custom event to a node; the handler updates caller-owned counter state and a label property. Expect exactly one handler call per dispatch, only the label's layout path dirtied, and documented behaviour for stale targets (`DispatchResult` = delivered / dropped_stale / queue_empty).
4. **Failure and teardown.** Run under a failing allocator at every allocation point (small trees) and `std.testing.allocator`. Expect errors propagate, failed inserts leave the tree unchanged, and teardown is leak-free.

## Functional requirements

- **FR-1 Generational identity.** `NodeId` is a copyable, comparable, hashable value (not a raw pointer), stable across sibling insert/remove and storage growth. After removal + slot reuse, old ids are rejected and new ids differ.
- **FR-2 Element tree.** Create root, insert children (ordered), remove subtrees, reparent, and iterate in deterministic documented order. Tree invariants hold after every operation (see CORE_SPEC).
- **FR-3 Caller-owned state.** Application state lives outside Zine; nodes carry an opaque payload pointer + app-chosen kind tag. No reactive signal/computed graph, no declarative reconciliation in 0.1.
- **FR-4 Localized invalidation.** Setting a property to its current value is a no-op. A real change dirties only the affected node and contract-defined ancestors/dependents; structure vs layout vs text dirtiness is distinguishable and queryable.
- **FR-5 Generic events.** Bounded queue; targeted dispatch to a `NodeId` via an app-provided handler callback; deterministic; structural mutation during dispatch is rejected; stale targets report `dropped_stale`. No capture/bubble/focus/input semantics in 0.1.
- **FR-6 Layout contract + one reference layout.** Explicit inputs (constraints, per-node layout properties, injected text metrics) produce an explicit rect per node. 0.1 ships one trivial reference layout (vertical stacking) solely to prove the contract end-to-end; no general solver.
- **FR-7 Injected text metrics.** Layout never touches a system font. Tests/examples inject a deterministic fake measurer; identical inputs give identical rects everywhere.
- **FR-8 Explicit memory contract.** Caller supplies persistent + frame-backing allocators. Every public allocation has a documented owner, lifetime/borrow rule, and failure path. Partial failures leave no half-mutated tree.
- **FR-9 Core Only execution.** Default build links/initializes no window, display server, GPU, renderer, or system font (proven per TECHNICAL_DESIGN §Headless execution).
- **FR-10 Deterministic tests.** No wall-clock, entropy, display, or real-font dependence. Same command ⇒ same result on Windows and Linux.
- **FR-11 Honest scope.** Docs/examples state the API is pre-1.0, list what is absent, and make no performance/support claims beyond measured test counts.

## Non-functional requirements

- **NFR-1 Hardware:** buildable/testable single-job on 8 GB RAM, i5-U-class CPU, integrated graphics; no GPU needed for any 0.1 test.
- **NFR-2 Determinism:** integer layout geometry; observable order never depends on hash-map iteration.
- **NFR-3 bounded memory:** fixed-capacity event queue; node/scratch capacities reported; no unbounded caches (none in 0.1).
- **NFR-4 Zig 0.17.1 only:** APIs verified against the pinned compiler; no dependencies in `build.zig.zon`.
- **NFR-5 Diagnosability:** capacity/occupancy queries for every Zine-owned store; allocation counting achievable by wrapping injected allocators (public diagnostics product deferred to 0.5).

## Scope of 0.1 (frozen)

| Item | Status | Note |
|---|---|---|
| Core public API foundation | **Required** | Minimal root-exported surface exercised by tests/example |
| Allocator & memory contracts | **Required** | Two injected allocators; failure contracts tested |
| Generational `NodeId` | **Required** | Packed u64; saturate-and-retire on overflow |
| Element tree | **Required** | Minimal retained tree; no widgets/styles |
| State management | **Required (narrow)** | Caller-owned payloads + per-node layout/text properties; no reactivity |
| Generic event system | **Required (narrow)** | Bounded queue + targeted dispatch; no propagation phases |
| Dirty-state model | **Required** | structure/layout/text active domains |
| Invalidation propagation | **Required (narrow)** | Ancestor propagation for layout; paint/hit/semantics deferred (no consumer) |
| Layout contracts | **Required** | Types + rules; one reference layout |
| Injected text metrics | **Required** | Vtable interface + deterministic fakes |
| Core Only headless execution | **Required** | Build/link/test-verified profile |
| Deterministic tests | **Required** | The primary deliverable |
| Memory diagnostics (public API) | **Deferred → 0.5** | 0.1: capacity queries + app-side wrapper counting only |
| Examples | **Required (1)** | One headless executable-spec example |
| Clock service | **Deferred** | Core reads no clock; events may carry a caller `timestamp_ns` value |

### Explicit non-goals

Native windows; GPU or CPU rendering; display list; font shaping, glyph rasterization, system-font discovery; image decoding; desktop platform backends; widget catalog; animation; theming/styling system; accessibility; clipboard; IME; focus/keyboard/pointer input semantics; virtualization; mobile/web support; full code-editor functionality; reactive framework; declarative diffing.

## Hardware constraints

8 GB RAM, ~235 GB storage, Intel Core i5 6th-gen U-series, integrated graphics, Windows primary OS, Linux CI (single job), Zig 0.17.1. The design must avoid large build graphs, parallel heavyweight compiler processes, large default dependencies, background threads, and large generated code. Runtime memory at 50k nodes is estimated in single-digit MB (see TECHNICAL_DESIGN §Memory; low–medium confidence pending measurement); build memory, not runtime memory, is the binding 8 GB constraint.

## Acceptance criteria (0.1 gate)

0.1 is done when **all** hold (a milestone advances when criteria are tested, not when code exists):

1. `zig fmt --check`, `zig build`, `zig build test` pass on Zig 0.17.1, single-job, Linux CI and Windows dev machine.
2. Scenario tests (PRD scenarios 1–4) pass deterministically headless, including stale-id, no-op mutation, failing-allocator, churn, and leak-free teardown cases (full matrix in TECHNICAL_DESIGN §Testing).
3. Default-build dependency graph and linked headless binary contain no window/GPU/renderer/font/image dependency; Core initializes none at runtime.
4. The one headless example runs; its rects/dirty sets match the documented expectations exactly.
5. Every public function documents ownership, borrowing valid-until points, and allocation-failure behaviour; docs claim no unimplemented feature.
6. `AGENTS.md` milestone text and roadmap acceptance criteria are updated at implementation kickoff (task T0 in IMPLEMENTATION_PLAN_0.1).

## Risks

- **Scope creep toward a framework:** reactive graphs, general layout solver, diagnostics product — each rejected for 0.1 (see DECISIONS).
- **Sibling-link rewiring bugs** in the intrusive tree representation — mitigated by invariant validation + fuzz-style tests (impl task T8).
- **External app-state ergonomics** prove awkward in the example — documented fallback (tree-parallel payload array) with a reconsideration trigger.
- **Silent test skipping** via Zig lazy analysis — mitigated by explicit test references + CI test-count floor.
- **Windows/Linux divergence** (floats, line endings, allocator behaviour) — mitigated by integer geometry, literal goldens, per-platform measurements.

## Dependencies and milestone boundaries

- **Depends on:** 0.0.1 (repo rules, memory/headless principles, minimal package, CI). Zero external dependencies.
- **Enables:** 0.2 may add one platform backend, window lifecycle, real input, basic controls, CPU renderer — all *outside* Core, consuming the contracts frozen here. 0.3 adds text shaping behind the metrics interface. 0.4 adds GPU backend + benchmarks. 0.5 adds the public diagnostics/inspector product.
- **Boundary rule:** Core must never depend on 0.2+ subsystems; every 0.1 interface (allocator, measurer, handler callback, removal hook) is application-supplied.
