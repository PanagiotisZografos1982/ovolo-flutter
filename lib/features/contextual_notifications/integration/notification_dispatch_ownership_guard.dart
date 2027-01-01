/// Shared in-memory guard tracking ownership of an outstanding native
/// notification dispatch operation across owner/gateway lifecycles.
///
/// Prevents constructing a replacement bridge or gateway from bypassing
/// unresolved native dispatch protection while an earlier platform `show`
/// Future has not yet settled.
///
/// Contains no timers and never releases ownership due to timeout, lifecycle
/// suspension, consent disablement, or disposal — only when the underlying
/// native Future actually settles (or synchronous initiation throws before
/// entering native async flight).
final class NotificationDispatchOwnershipGuard {
  int _nextToken = 1;
  int? _activeToken;

  /// Whether an unresolved native notification dispatch is currently
  /// outstanding under this guard.
  bool get hasUnresolvedDispatch => _activeToken != null;

  /// Synchronously attempts to acquire exclusive native dispatch ownership.
  ///
  /// Returns an idempotent release callback on success, or `null` if an
  /// unresolved native dispatch is already active.
  void Function()? tryAcquire() {
    if (_activeToken != null) {
      return null;
    }
    final token = _nextToken++;
    _activeToken = token;
    var released = false;
    return () {
      if (released || _activeToken != token) {
        return;
      }
      released = true;
      _activeToken = null;
    };
  }
}
