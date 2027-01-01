# Zine 0.1 — IMPLEMENTATION_PLAN: Core & Headless

Baseline `main` @ `e66ab6f87d299b93085707d5de6b77b5b92d2e803a079b17ea848c873b5bdf20`. Complexity is relative (S/M/L), not a time promise. Every task ends with its tests green; no task adds behavior without tests (AGENTS.md). Exact file paths are *likely* affected files.

## T0 — Kickoff doc truth-up
- **Goal:** remove the stale-milestone trap before code lands.
- **Preconditions:** design approved.
- **Files:** `AGENTS.md` (milestone line → 0.1, scope guard updated), `docs/ROADMAP.md` (0.1 acceptance criteria from PRD), `README.md` status line, `docs/ARCHITECTURE.md` (annotate: Core Only deterministic-clock/mock-input profile deferred per D12; six dirty domains superseded for 0.1 per D06), `docs/MEMORY_MODEL.md` (annotate frame-arena Core use deferred per D10/U7), `docs/VISION.md` (footnote Rune referent ambiguity, U9).
- **Dependencies:** none. **Order:** first.
- **Tests:** n/a (docs). **Acceptance:** no doc instructs contributors to avoid implementing 0.1; roadmap carries PRD acceptance criteria verbatim.
- **Risks:** scope wording disagrees with PRD — copy, don't paraphrase. **Complexity:** S.

## T1 — Identity + storage primitives
- **Goal:** `NodeId` + generational slot storage with freelist; measure `@sizeOf(Slot)`.
- **Preconditions:** T0. **Files:** `src/core/id.zig`, `src/core/storage.zig`, `src/root.zig` (re-exports + explicit test refs, D13).
- **Dependencies:** none in-tree. **Order:** before tree.
- **Tests:** id validity/stale/reuse/generation-overflow-retire (private comptime generation-width parameter instantiated at 2 bits in tests), zero-id invalid, storage growth + freelist reuse, failure-injection on growth. `max_nodes` caps slot-array length (InvalidConfig beyond ceiling).
- **Acceptance:** tests pass; `@sizeOf` values recorded in a test/diagnostic print; U1 estimate replaced by measured size.
- **Risks:** resize/remap stale-slice bugs (0.17.1 probe evidence) — grow-before-link discipline. **Complexity:** M.

## T2 — Tree core operations
- **Goal:** createRoot/insertChild/removeSubtree/reparent/iterate + payload/text setters + removal hook + `validate()`.
- **Preconditions:** T1. **Files:** `src/core/tree.zig` (App type per CORE_SPEC §8).
- **Dependencies:** T1. **Order:** after T1.
- **Tests:** invariants after every op (O(n) `validate(allocator)` in harness), cycle/self/root reparent rejection, root removal + re-create, empty-tree validate, deep-chain (10k) iterative walks, subtree-delete hook order (children-before-parents) + stale descendants, hook exactly-once incl. deinit, insert/delete atomicity under failure injection.
- **Acceptance:** invariant suite green; no recursion anywhere (grep-verifiable).
- **Risks:** sibling rewiring — highest bug surface; validate() + scenario fuzz. **Complexity:** L.

## T3 — Invalidation + flush skeleton
- **Goal:** DirtyMask, propagate/clear rules, `subtree_dirty`, `flushLayout` control flow with a stub-size pass (real layout in T5).
- **Preconditions:** T2. **Files:** `src/core/tree.zig`, `src/core/layout.zig` (types only initially).
- **Dependencies:** T2. **Order:** before events (events dirty, flush clears).
- **Tests:** exact-mask table from TECHNICAL_DESIGN §7 per mutation (own bits exact; aggregates conservative pre-flush, exact post-flush — incl. the A→B reparent aggregate case); coalescing; no-op sets; changed-input flush (new avail/measurer on clean tree); idle flush O(1) via `flushNodesVisited()` == 0.
- **Acceptance:** mask-equality tests pass for insertion/remove/reparent/setText/setPayload/setLayoutProps cases; `dirty/subtreeDirty/rect` queries behave per CORE_SPEC §9 (stale → InvalidNodeId, never-flushed → zero rect).
- **Risks:** aggregate false positives — post-order recompute contract tests. **Complexity:** M.

## T4 — Event ring + dispatch
- **Goal:** fixed ring queue, `Event/Payload`, targeted `dispatchNext`, reentrancy guard, `dropped_stale`.
- **Preconditions:** T2 (payload writes), T3 (handlers invalidate). **Files:** `src/core/event.zig`, `src/core/tree.zig` (guard integration).
- **Dependencies:** T2, T3. **Order:** after T3.
- **Tests:** FIFO exactly-once, QueueFull leaves queue unchanged, stale-target `dropped_stale`, empty-queue `queue_empty`, handler-error propagates and event is consumed (pop-first), guard cleared on error path, structural-op/nested-dispatch/flush-during-dispatch → ReentrantMutation, handler payload-write + enqueue during dispatch succeed.
- **Acceptance:** hostile-handler suite (E4) green.
- **Risks:** guard bypass via callback reentry — single depth counter, tested. **Complexity:** M.

## T5 — Metrics interface + reference layout
- **Goal:** `TextMeasurer` vtable, milli-px types, vertical-stack reference layout over dirty paths, saturating math.
- **Preconditions:** T3. (T4 not required.) **Files:** `src/core/metrics.zig`, `src/core/layout.zig` (incl. `setLayoutProps` on App).
- **Dependencies:** T3. **Order:** after T3/T4.
- **Tests:** exact rects vs monospace/table fakes (incl. published §16 expectation 70000x20000), empty text, 1px container, zero/huge measurer, precedence/clamp table cases (explicit vs content vs parent clamp, min_w overflow, leaf-only text, empty box), idempotent reflush, PRD scenario 1 end-to-end.
- **Acceptance:** scenario 1 rects match PRD expectations exactly on Windows + Linux.
- **Risks:** width-resolution rule ambiguity for boxes — pin rules in tests first (TECHNICAL_DESIGN §8). **Complexity:** L.

## T6 — Memory hardening
- **Goal:** two-allocator wiring finalized, arena reset discipline, reserveNodes, exhaustive failure injection, churn/retention tests.
- **Preconditions:** T1–T5. **Files:** `src/core/tree.zig`, `src/core/storage.zig`, `src/core/event.zig`, `src/tests/scenarios.zig`.
- **Dependencies:** T5. **Order:** after T5.
- **Tests:** `checkAllAllocationFailures` over every fallible op (small trees); 1k/10k churn capacity-stability; steady-state-zero measurement harness (phased counters, exclusions per D10/research); teardown leak-free everywhere.
- **Acceptance:** failure suite green; first measured bytes/node published in test output (no claims beyond it).
- **Risks:** injection cost O(allocs²) — cap exhaustive runs at ≤64-node trees. **Complexity:** M.

## T7 — Headless verification in build/CI
- **Goal:** prove Core Only in the real build: `link_libc=false`; new default-built `zine_headless_check` exe (constructs App from fakes alone); fmt widened to `src/`; forbidden-import grep over `src/core` with colocated test blocks stripped (std.debug allowed in tests only); Linux link audit (`ldd`/`nm` allowlist on that binary); test-count floor (first probe the actual Zig 0.17.1 runner summary format, record baseline count literal in CI, fail on regression); poisoned-env run. PR-triggered CI already gives every design/impl PR Linux evidence — no trigger change needed.
- **Preconditions:** T1–T6 code exists. **Files:** `build.zig`, `.github/workflows/ci.yml`, `docs/BUILD_SYSTEM.md` (update commands).
- **Dependencies:** T6. **Order:** after code complete; one sequential CI job retained.
- **Tests:** the audits themselves. **Acceptance:** CI fails if a forbidden import or non-allowlisted library appears; baseline dynamic-dep list recorded.
- **Risks:** audit brittleness across runners — allowlist = libc/ld/vdso (+libm if present), recorded baseline.
- **Complexity:** M.

## T8 — Scenario + invariant completion
- **Goal:** full PRD scenario suite (1–4) + per-category matrix (TECHNICAL_DESIGN §11) + invariant fuzzing (random op sequences vs `validate()`, seeded).
- **Preconditions:** T6. **Files:** `src/tests/scenarios.zig`, per-module colocated tests.
- **Dependencies:** T6 (T7 independent). **Order:** after T6.
- **Tests:** this task *is* the test completion, incl. a model oracle (test-side shadow tree: expected dirty sets per §7 table + naive recompute-all rect oracle) so invalidation/layout false negatives are caught. **Acceptance:** every PRD acceptance criterion maps to ≥1 named test; seeded fuzz (structural invariants *and* oracle comparison) runs fixed, bounded iteration counts in CI budget.
- **Risks:** fuzz runtime on i5-U — bounded iterations, small trees for exhaustive paths. **Complexity:** L.

## T9 — Example + benchmarks/experiments
- **Goal:** one headless example (counter/label, PRD scenario 3) as an executable spec; benchmark harness + experiments E1/E2 (+E3/E5 instances) with raw results under `docs/benchmarks/` (impl-phase decision on location).
- **Preconditions:** T5 (layout), T8 scenarios passing. **Files:** `examples/headless_counter.zig` (new build step `example`, default CI unchanged), `bench/main.zig` (separate `bench` exe step; not part of `zig build test`, so benchmarks never run in the unit suite).
- **Dependencies:** T8. **Order:** last functional task.
- **Tests:** example output asserted in CI (rects/dirty sets); benchmarks record protocol metadata (Zig/hardware/mode) with every result.
- **Acceptance:** example runs headless on both OSes; E1/E2 results recorded with U1/U2/U3 dispositions updated in DECISIONS.
- **Risks:** benchmark noise on shared hardware — medians + repetition, no claims beyond data. **Complexity:** M.

## T10 — API freeze review + 0.1 closeout docs
- **Goal:** freeze stable-for-0.1 surface (CORE_SPEC § markers), resolve/mark every *evolvable* detail, update README/ROADMAP status, record measured numbers honestly.
- **Preconditions:** T7–T9. **Files:** `docs/*`, `README.md`, `build.zig.zon` (version → 0.1.0 at release time, separate decision).
- **Dependencies:** all. **Order:** final.
- **Tests:** full suite + CI green. **Acceptance:** PRD acceptance criteria 1–6 each evidenced; unresolved list carried forward honestly (U-items updated, none silently dropped).
- **Risks:** freeze churn — changes after T10 need DECISIONS entries. **Complexity:** S.

## Dependency graph (summary)

T0 → T1 → T2 → T3 → T4 → T5 → T6 → T8 → T9 → T10; T6 → T7 → T10. T4 needs T3; T5 needs T3; T7 needs T6 code but not T8/T9.

## Experiments (scheduled in T9 unless noted; no results claimed in design)

- **E1 Storage shoot-out:** slotmap vs chunked-slab at 1k/10k/50k/1M (chain/broad/balanced): `@sizeOf`, RSS, insert/delete/reparent/preorder timings on the 8 GB baseline; LIFO vs FIFO freelist locality. Decides U1/U2/U3. 1M runs are local bounded experiments, not CI steps.
- **E2 Invalidation accounting:** node-visit counts (`flushNodesVisited`) for sparse leaf update in 50k tree, with/without aggregate pruning; deep-chain and broad-root cases (§7 worst cases).
- **E3 Generation exhaustion:** comptime 2-bit generation storage; churn one slot past retirement; assert no id resurrection and diagnostics/counter behaviour.
- **E4 Hostile handlers:** delete-target/ancestor/sibling, slot-reuse race, nested dispatch/flush from handlers, hook/measurer reentrancy — assert matrix behaviour, zero crashes under debug invariants. (Continuous with T4 tests.)
- **E5 Depth stress:** 50k chain build/layout/delete under a deliberately small test-thread stack; all traversals iterative.
- **E6 Failure injection:** fail every allocation point in create/insert/subtree-delete/flush-reserve (small trees, exhaustive); assert atomicity invariants. (Continuous with T6.)
