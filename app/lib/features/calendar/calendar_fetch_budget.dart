// Raw network permits outlive logical attempts and retired calendar owners.

class CalendarFetchBudget {
  static const perSourceLimit = 2;
  static const totalLimit = 8;

  final _outstanding = <(Object, String), int>{};
  int _total = 0;

  int get outstanding => _total;

  CalendarFetchPermit? tryAcquire(Object accountEpoch, String sourceId) {
    final key = (accountEpoch, sourceId);
    final count = _outstanding[key] ?? 0;
    if (_total >= totalLimit || count >= perSourceLimit) return null;
    _total++;
    _outstanding[key] = count + 1;
    return CalendarFetchPermit._(() {
      _total--;
      if (_outstanding[key] == 1) {
        _outstanding.remove(key);
      } else {
        _outstanding[key] = _outstanding[key]! - 1;
      }
    });
  }
}

class CalendarFetchPermit {
  CalendarFetchPermit._(this._release);
  void Function()? _release;

  /// Only the original raw future's completion/error may release its permit.
  void release() {
    final release = _release;
    _release = null;
    release?.call();
  }
}
