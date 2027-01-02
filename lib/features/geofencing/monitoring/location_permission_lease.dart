final class LocationPermissionLease {
  Object? _owner;

  void Function()? tryAcquire(Object owner) {
    if (_owner != null) {
      return null;
    }
    _owner = owner;
    var released = false;
    return () {
      if (released || !identical(_owner, owner)) {
        return;
      }
      released = true;
      _owner = null;
    };
  }

  bool get isHeld => _owner != null;
}
