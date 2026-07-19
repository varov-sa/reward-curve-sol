// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PiecewiseRewardCurve
/// @notice Stores a contiguous piecewise linear emission curve.
/// @dev Segments are kept in a mapping with one-based indexes.
contract PiecewiseRewardCurve {
    /// @notice Maximum number of segments accepted by the curve.
    uint256 public constant MAX_SEGMENTS = 64;

    /// @notice Segment definition with linear rates at both endpoints.
    struct Segment {
        uint64 startTime;
        uint64 endTime;
        uint128 startRate;
        uint128 endRate;
    }

    /// @notice Input payload used by the batch administration helpers.
    struct SegmentInput {
        uint64 startTime;
        uint64 endTime;
        uint128 startRate;
        uint128 endRate;
    }

    /// @notice Curve administrator.
    address public admin;

    /// @notice Pending administrator awaiting acceptance.
    address public pendingAdmin;

    /// @notice Inclusive start of the supported time window.
    uint64 public immutable curveStart;

    /// @notice Inclusive end of the supported time window.
    uint64 public immutable curveEnd;

    /// @notice Number of contiguous segments appended so far.
    uint256 public segmentCount;

    /// @notice When true, no further segments may be appended.
    bool public frozen;

    mapping(uint256 => Segment) private _segments;

    /// @notice Emitted when a new administrator is proposed.
    event AdminTransferStarted(address indexed currentAdmin, address indexed pendingAdmin);

    /// @notice Emitted when a proposed administrator accepts the role.
    event AdminTransferAccepted(address indexed previousAdmin, address indexed newAdmin);

    /// @notice Emitted for every appended segment.
    event SegmentAdded(
        uint256 indexed index,
        uint64 startTime,
        uint64 endTime,
        uint128 startRate,
        uint128 endRate
    );

    /// @notice Emitted when the curve is permanently frozen.
    event CurveFrozen(uint256 indexed segmentCount);

    /// @notice Raised when the caller is not the administrator.
    error Unauthorized();

    /// @notice Raised for a zero or unchanged administrator address.
    error InvalidAdmin();

    /// @notice Raised when the constructor window is empty.
    error InvalidCurveWindow();

    /// @notice Raised when a segment is empty or outside the curve window.
    error InvalidSegment();

    /// @notice Raised when a segment does not start at the previous end.
    error SegmentsNotContiguous();

    /// @notice Raised when the segment cap would be exceeded.
    error SegmentLimitReached();

    /// @notice Raised when administration is attempted after a freeze.
    error CurveIsFrozen();

    /// @notice Raised when an administrator acceptance has no pending account.
    error NoPendingAdmin();

    /// @notice Raised when a time range is reversed.
    error InvalidTimeRange();

    /// @notice Raised when a segment lookup misses the stored range.
    error SegmentNotFound();

    /// @notice Raised when a batch contains no entries.
    error EmptyBatch();

    modifier onlyAdmin() {
        if (msg.sender != admin) revert Unauthorized();
        _;
    }

    /// @param initialAdmin Address that may append segments and freeze the curve.
    /// @param startTime Inclusive start of the supported time window.
    /// @param endTime Inclusive end of the supported time window.
    constructor(address initialAdmin, uint64 startTime, uint64 endTime) {
        if (initialAdmin == address(0)) revert InvalidAdmin();
        if (endTime <= startTime) revert InvalidCurveWindow();
        admin = initialAdmin;
        curveStart = startTime;
        curveEnd = endTime;
    }

    /// @notice Append one segment to the end of the curve.
    /// @dev Segments must start exactly at curveStart or the previous segment end.
    function addSegment(SegmentInput calldata input) external onlyAdmin {
        if (frozen) revert CurveIsFrozen();
        _addSegment(input);
    }

    /// @notice Append several contiguous segments in a single call.
    /// @dev Reverts atomically if any entry is invalid.
    function addSegments(SegmentInput[] calldata inputs) external onlyAdmin {
        if (frozen) revert CurveIsFrozen();
        if (inputs.length == 0) revert EmptyBatch();
        if (inputs.length > MAX_SEGMENTS - segmentCount) revert SegmentLimitReached();
        for (uint256 i = 0; i < inputs.length; i++) {
            _addSegment(inputs[i]);
        }
    }

    /// @notice Permanently stop future segment additions.
    function freezeCurve() external onlyAdmin {
        if (frozen) revert CurveIsFrozen();
        frozen = true;
        emit CurveFrozen(segmentCount);
    }

    /// @notice Start a two-step administrator transfer.
    function transferAdmin(address nextAdmin) external onlyAdmin {
        if (nextAdmin == address(0) || nextAdmin == admin) revert InvalidAdmin();
        pendingAdmin = nextAdmin;
        emit AdminTransferStarted(admin, nextAdmin);
    }

    /// @notice Accept a previously started administrator transfer.
    function acceptAdmin() external {
        if (msg.sender != pendingAdmin) revert NoPendingAdmin();
        address previous = admin;
        admin = pendingAdmin;
        pendingAdmin = address(0);
        emit AdminTransferAccepted(previous, admin);
    }

    /// @notice Return cumulative emissions from curveStart through timestamp.
    /// @dev Returns zero before curveStart and caps at curveEnd after the window.
    function emissionAt(uint64 timestamp) public view returns (uint256 total) {
        if (timestamp <= curveStart) return 0;
        uint64 cap = timestamp < curveEnd ? timestamp : curveEnd;
        uint256 count = segmentCount;
        for (uint256 i = 1; i <= count; i++) {
            Segment memory segment = _segments[i];
            if (cap <= segment.startTime) break;
            uint64 segmentEnd = cap < segment.endTime ? cap : segment.endTime;
            total += _integral(segment, segment.startTime, segmentEnd);
            if (cap <= segment.endTime) break;
        }
        return total;
    }

    /// @notice Return emissions accumulated between two timestamps.
    function emissionBetween(uint64 from, uint64 to) external view returns (uint256) {
        if (to < from) revert InvalidTimeRange();
        return emissionAt(to) - emissionAt(from);
    }

    /// @notice Return the instantaneous emission rate at timestamp.
    /// @dev Returns zero outside the supported window and in uncovered gaps.
    function rateAt(uint64 timestamp) external view returns (uint256) {
        if (timestamp < curveStart || timestamp > curveEnd) return 0;
        uint256 count = segmentCount;
        for (uint256 i = 1; i <= count; i++) {
            Segment memory segment = _segments[i];
            if (timestamp < segment.startTime) break;
            if (timestamp < segment.endTime) return _rateAt(segment, timestamp);
            if (timestamp == segment.endTime) {
                if (i < count && _segments[i + 1].startTime == timestamp) continue;
                return segment.endRate;
            }
        }
        return 0;
    }

    /// @notice Return cumulative emissions over the whole supported window.
    function totalEmission() external view returns (uint256) {
        return emissionAt(curveEnd);
    }

    /// @notice Read one stored segment by its one-based index.
    function segmentAt(uint256 index) external view returns (Segment memory) {
        if (index == 0 || index > segmentCount) revert SegmentNotFound();
        return _segments[index];
    }

    /// @notice Read every stored segment in append order.
    function allSegments() external view returns (Segment[] memory result) {
        uint256 count = segmentCount;
        result = new Segment[](count);
        for (uint256 i = 1; i <= count; i++) {
            result[i - 1] = _segments[i];
        }
    }

    /// @notice Return the immutable curve window and current segment count.
    function curveWindow() external view returns (uint64, uint64, uint256, bool) {
        return (curveStart, curveEnd, segmentCount, frozen);
    }

    function _addSegment(SegmentInput calldata input) private {
        if (input.endTime <= input.startTime) revert InvalidSegment();
        if (input.startTime < curveStart || input.endTime > curveEnd) revert InvalidSegment();
        if (segmentCount >= MAX_SEGMENTS) revert SegmentLimitReached();
        uint256 expectedStart = segmentCount == 0
            ? uint256(curveStart)
            : uint256(_segments[segmentCount].endTime);
        if (uint256(input.startTime) != expectedStart) revert SegmentsNotContiguous();
        uint256 index = segmentCount + 1;
        _segments[index] = Segment({
            startTime: input.startTime,
            endTime: input.endTime,
            startRate: input.startRate,
            endRate: input.endRate
        });
        segmentCount = index;
        emit SegmentAdded(index, input.startTime, input.endTime, input.startRate, input.endRate);
    }

    function _integral(
        Segment memory segment,
        uint64 from,
        uint64 to
    ) private pure returns (uint256) {
        if (to <= from) return 0;
        uint256 rateFrom = _rateAt(segment, from);
        uint256 rateTo = _rateAt(segment, to);
        return uint256(to - from) * (rateFrom + rateTo) / 2;
    }

    function _rateAt(Segment memory segment, uint64 timestamp) private pure returns (uint256) {
        if (timestamp <= segment.startTime) return segment.startRate;
        if (timestamp >= segment.endTime) return segment.endRate;
        uint256 elapsed = uint256(timestamp - segment.startTime);
        uint256 duration = uint256(segment.endTime - segment.startTime);
        if (duration == 0) return segment.startRate;
        int256 delta = int256(uint256(segment.endRate)) - int256(uint256(segment.startRate));
        int256 interpolated = int256(uint256(segment.startRate)) + (delta * int256(elapsed)) / int256(duration);
        if (interpolated < 0) return 0;
        return uint256(interpolated);
    }
}
