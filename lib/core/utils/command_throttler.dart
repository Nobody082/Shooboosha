import 'dart:async';

/// Leading + trailing command throttler designed for real-time RC control.
///
/// - Executes immediately on the leading edge when idle so initial touch has 0ms lag.
/// - Coalesces rapid intermediate updates within [interval] and sends the latest
///   pending update on the trailing edge.
/// - [cancel] immediately aborts any scheduled trailing callback (critical when
///   sending an immediate `STOP` on joystick release so stale `MOVE` packets
///   never fire afterwards).
class CommandThrottler {
  CommandThrottler({required this.interval});

  final Duration interval;

  Timer? _cooldownTimer;
  void Function()? _pendingAction;

  bool get isCoolingDown => _cooldownTimer?.isActive ?? false;

  void run(void Function() action) {
    if (!isCoolingDown) {
      action();
      _startCooldown();
    } else {
      _pendingAction = action;
    }
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(interval, () {
      final trailing = _pendingAction;
      _pendingAction = null;
      if (trailing != null) {
        trailing();
        _startCooldown();
      }
    });
  }

  /// Cancels any pending trailing execution immediately and resets cooldown.
  void cancel() {
    _pendingAction = null;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
  }

  void dispose() {
    cancel();
  }
}
