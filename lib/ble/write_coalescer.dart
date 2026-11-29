import 'dart:async';

/// Coalesces rapid continuous control updates (such as volume or EQ slider drags)
/// so the BLE GATT write queue is never flooded while always delivering the final value.
///
/// Behavior:
/// - Leading edge: dispatches immediately if idle and [minInterval] has elapsed.
/// - Coalescing: rapid intermediate values overwrite any queued pending value.
/// - Trailing edge: once the cooldown window elapses, the latest pending value is sent.
/// - Cancellation: calling [cancel] drops any pending unsent update immediately
///   (used on disconnect / releaseConnection).
class WriteCoalescer<T> {
  WriteCoalescer({
    required this.onSend,
    this.minInterval = const Duration(milliseconds: 65),
  });

  final Future<void> Function(T value) onSend;
  final Duration minInterval;

  bool _hasPending = false;
  T? _pendingValue;
  bool _inFlight = false;
  DateTime? _lastSentAt;
  Timer? _cooldownTimer;
  final List<Completer<void>> _waiters = <Completer<void>>[];
  bool _disposed = false;

  /// Enqueues [value] for coalesced delivery.
  ///
  /// The returned future completes once [value] (or a newer superseding value)
  /// has been dispatched, or when the coalescer is cancelled/disposed.
  Future<void> add(T value) {
    if (_disposed) return Future<void>.value();

    final completer = Completer<void>();
    _waiters.add(completer);
    _pendingValue = value;
    _hasPending = true;

    _scheduleOrDispatch();
    return completer.future;
  }

  void _scheduleOrDispatch() {
    if (_disposed || _inFlight || !_hasPending) return;

    final now = DateTime.now();
    if (_lastSentAt != null && minInterval > Duration.zero) {
      final elapsed = now.difference(_lastSentAt!);
      if (elapsed < minInterval) {
        _cooldownTimer?.cancel();
        _cooldownTimer = Timer(minInterval - elapsed, _scheduleOrDispatch);
        return;
      }
    }

    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    unawaited(_dispatch());
  }

  Future<void> _dispatch() async {
    if (_disposed || _inFlight || !_hasPending) return;

    _inFlight = true;
    final value = _pendingValue as T;
    _hasPending = false;
    _pendingValue = null;

    // Snapshot waiters associated with this batch.
    final batchWaiters = List<Completer<void>>.from(_waiters);
    _waiters.clear();

    try {
      await onSend(value);
      _lastSentAt = DateTime.now();
      for (final c in batchWaiters) {
        if (!c.isCompleted) c.complete();
      }
    } catch (error, stackTrace) {
      _lastSentAt = DateTime.now();
      for (final c in batchWaiters) {
        if (!c.isCompleted) c.completeError(error, stackTrace);
      }
    } finally {
      _inFlight = false;
      if (_hasPending && !_disposed) {
        _scheduleOrDispatch();
      }
    }
  }

  /// Drops any pending unsent update and cancels active timers without disposing.
  void cancel() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _hasPending = false;
    _pendingValue = null;
    for (final c in _waiters) {
      if (!c.isCompleted) c.complete();
    }
    _waiters.clear();
  }

  /// Permanently disposes this coalescer and cancels pending work.
  void dispose() {
    _disposed = true;
    cancel();
  }
}
