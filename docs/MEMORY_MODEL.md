# Memory Model

## Ownership contract
Every allocation must have an identifiable owner, lifetime, and failure path. The application should be able to supply allocators for long-lived state and temporary work. Public APIs must document whether they borrow, copy, or take ownership of data.

## Intended allocation domains
- **Application/persistent allocator:** objects that survive frames.
- **Frame arena:** temporary layout, event, and display-list work; reset only after all consumers finish.
- **Pools/slabs:** candidate storage for frequently created nodes, with explicit capacity and growth behavior.
- **Bounded caches:** text, image, and rendering caches with documented maximums and trim/eviction behavior.
- **Backend resources:** GPU and platform resources with explicit destruction and synchronization rules.

## Rules
1. No undocumented hidden allocation.
2. Allocation failure must be handled; do not silently assume memory is available.
3. Every borrowed slice/string must state the lifetime during which it is valid.
4. Cache growth must be bounded or explicitly application-configured.
5. Frame-temporary memory must not escape its frame lifetime.
6. Resource destruction must be deterministic and safe with respect to backend work in flight.

## Performance target, not a universal guarantee
For defined warmed-up static workloads, aim for zero Zine-owned heap allocations during a steady-state frame. This is not a ban on allocations and is not a promise for arbitrary applications, text changes, cache misses, or resource creation.

## Diagnostics
Future diagnostics should expose allocation counts/bytes, high-water marks, pool occupancy, cache usage, and trim events without requiring a heavyweight profiler.
