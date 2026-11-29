import 'package:flutter/foundation.dart';

/// Defines the timing strategy for focus recalculations.
///
/// Focus computation involves geometry calculations for all items. While optimized,
/// doing this too frequently on lower-end devices can affect scroll performance.
/// This policy allows you to balance responsiveness vs. CPU usage.
///
/// This policy does **not** change how focus is computed; it only changes when
/// the engine schedules compute passes in response to:
/// - scroll notifications (drag/fling/settle),
/// - scroll controller ticks (programmatic scroll), and
/// - viewport/metrics changes.
@immutable
sealed class ScrollSpyUpdatePolicy {
  const ScrollSpyUpdatePolicy();

  /// Recalculates focus on every frame while scrolling.
  ///
  /// In practice, the engine still coalesces work to **at most one compute per
  /// rendered frame**, but it will attempt to run on every frame while scroll
  /// offset is changing.
  ///
  /// Use this for highly responsive effects (e.g., interpolating UI from
  /// `focusProgress` as the user drags).
  const factory ScrollSpyUpdatePolicy.perFrame() = PerFrameUpdatePolicy;

  /// Defers calculation until scrolling stops (with a debounce delay).
  ///
  /// A pause during a drag keeps the previous focus. A new drag during the
  /// debounce restarts the wait for scrolling to settle.
  const factory ScrollSpyUpdatePolicy.onScrollEnd({Duration debounce}) =
      OnScrollEndUpdatePolicy;

  /// A balanced strategy:
  /// - Updates per-frame when the user is actively dragging (finger down).
  /// - Throttles updates during ballistic scrolling (fling).
  /// - Ensures a final update when scrolling stops.
  const factory ScrollSpyUpdatePolicy.hybrid({
    Duration scrollEndDebounce,
    Duration ballisticInterval,
    bool computePerFrameWhileDragging,
  }) = HybridUpdatePolicy;
}

/// Strategy: Compute focus on every frame.
///
/// This provides the smoothest visual updates for effects driven by `focusProgress`
/// or `distanceToAnchor`.
@immutable
final class PerFrameUpdatePolicy extends ScrollSpyUpdatePolicy {
  /// Creates a per-frame update policy.
  const PerFrameUpdatePolicy();

  @override
  String toString() => 'ScrollSpyUpdatePolicy.perFrame()';
}

/// Strategy: Compute focus only when scrolling settles.
///
/// The cheapest option in terms of CPU.
/// The `debounce` parameter avoids triggering calculations during brief pauses in a scroll gesture.
///
/// Trade-off:
/// - `primaryId` / `focusedIds` can remain stale while the user is actively
///   scrolling, then update once after settle.
@immutable
final class OnScrollEndUpdatePolicy extends ScrollSpyUpdatePolicy {
  /// The duration to wait after the last scroll event before triggering a computation.
  final Duration debounce;

  /// Creates a scroll-end update policy with an optional debounce.
  const OnScrollEndUpdatePolicy({
    this.debounce = const Duration(milliseconds: 80),
  }) : assert(debounce >= Duration.zero);

  @override
  String toString() => 'ScrollSpyUpdatePolicy.onScrollEnd(debounce: $debounce)';
}

/// Strategy: Adaptive frequency based on scroll state.
///
/// - **User Drag:** High frequency (optional).
/// - **Ballistic Fling:** Throttled frequency (e.g., 20fps).
/// - **Idle:** No updates.
///
/// This is the recommended default for most feed applications.
@immutable
final class HybridUpdatePolicy extends ScrollSpyUpdatePolicy {
  /// The duration to wait after scrolling settles before the final reliable pass.
  final Duration scrollEndDebounce;

  /// The minimum interval between computations during ballistic scrolling (flinging).
  ///
  /// Setting this to `50ms` (~20fps) significantly reduces CPU load during fast scrolls
  /// while still keeping the primary ID reasonably up to date.
  final Duration ballisticInterval;

  /// Whether to compute per-frame while the user is physically dragging the list.
  ///
  /// When false, focus stays on the current item during drags reported by the
  /// scope. If all drag notifications are filtered out, controller ticks use
  /// [ballisticInterval] for updates.
  final bool computePerFrameWhileDragging;

  /// Creates a hybrid update policy tuned for drag + ballistic scrolling.
  const HybridUpdatePolicy({
    this.scrollEndDebounce = const Duration(milliseconds: 80),
    this.ballisticInterval = const Duration(milliseconds: 50),
    this.computePerFrameWhileDragging = true,
  }) : assert(scrollEndDebounce >= Duration.zero),
       assert(ballisticInterval > Duration.zero);

  @override
  String toString() =>
      'ScrollSpyUpdatePolicy.hybrid('
      'scrollEndDebounce: $scrollEndDebounce, '
      'ballisticInterval: $ballisticInterval, '
      'computePerFrameWhileDragging: $computePerFrameWhileDragging'
      ')';
}
