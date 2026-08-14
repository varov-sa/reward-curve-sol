# Deployment checklist

## Before deployment

- Choose an administrator address that can append the initial phases.
- Confirm `curveStart` and `curveEnd` in the target chain timestamp domain.
- Model the intended schedule off-chain and verify the first and last phase rates.
- Decide whether the curve should be frozen after the final phase is appended.

## Deployment

- Compile with `python3 scripts/compile.py` and confirm the ABI contains `emissionAt`.
- Deploy `PiecewiseRewardCurve` with the administrator and time window.
- Append phases with `addSegment` or `addSegments` in chronological order.
- Call `emissionAt` at several timestamps and compare against the off-chain model.

## After deployment

- Publish the curve window and segment list to downstream integrators.
- Freeze the curve if no further phases should be added.
- Start the two-step administrator transfer only when the next operator is ready.
- Keep the compile output and deployment parameters with release notes.
