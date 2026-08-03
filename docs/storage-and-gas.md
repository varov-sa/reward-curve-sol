# Storage and gas notes

## Storage layout

- `curveStart` and `curveEnd` are immutable and live in bytecode rather than storage.
- `admin`, `pendingAdmin`, `segmentCount`, and `frozen` share the first storage region.
- Each `Segment` stores two `uint64` timestamps and two `uint128` rates in two slots.
- Segment indexes are one-based; index zero is intentionally unused.

## Query cost

- `emissionAt` walks segments in append order and stops at the queried timestamp.
- `rateAt` stops at the first segment whose end is at or after the timestamp.
- The 64 segment cap bounds worst-case view gas for on-chain integrators.
- `allSegments` copies the full curve and is intended for off-chain callers.

## Integration notes

- Cumulative emissions are monotonic because each segment has non-negative rates.
- Integer division in the trapezoid calculation rounds down by at most one rate unit per segment.
- Uncovered time between the last segment and `curveEnd` contributes zero emissions.
- A frozen curve still answers every view function without additional storage writes.
