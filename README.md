# reward-curve-sol

A self-contained Solidity implementation of a piecewise linear reward emission curve. The contract stores contiguous segments in a mapping and answers cumulative emission queries through `emissionAt(time)`.

## Motivation

Emission schedules are often described as a sequence of straight-line phases. Keeping the phases contiguous makes cumulative rewards auditable without an off-chain indexer. The implementation favours a small storage surface and bounded loops over at most 64 segments.

## Behaviour

- `addSegment` appends one phase and requires the phase to start at the previous end.
- `addSegments` appends a batch atomically and rejects empty or oversized batches.
- `emissionAt` integrates each phase from `curveStart` up to the queried timestamp.
- Queries before `curveStart` return zero; queries after `curveEnd` are capped at `curveEnd`.
- `rateAt` reports the instantaneous rate and treats uncovered gaps as zero.
- `emissionBetween` returns the difference between two cumulative queries.
- `freezeCurve` permanently disables further phase additions.
- Administrator transfer uses a two-step accept pattern.

## Usage

```solidity
PiecewiseRewardCurve curve = new PiecewiseRewardCurve(admin, 1_700_000_000, 1_730_000_000);

curve.addSegment(
    PiecewiseRewardCurve.SegmentInput({
        startTime: 1_700_000_000,
        endTime: 1_715_000_000,
        startRate: 1 ether,
        endRate: 0.5 ether
    })
);

uint256 emitted = curve.emissionAt(1_710_000_000);
```

## Caveats

- Segments must be contiguous; the curve does not infer missing ranges.
- The segment cap is 64, which keeps view calls bounded but limits very fine-grained schedules.
- Rate interpolation uses integer arithmetic and rounds down to whole rate units.
- The contract is a calculation primitive, not a token distributor.

## Compile check

```sh
python3 scripts/compile.py
```
