import 'dart:async';

class LastStream<T> {
  final Stream<T> _source;
  T? _latest;
  bool _hasValue = false;
  late final StreamSubscription<T> _sub;
  final List<({Completer<T> completer, bool Function(T) matches})> _waiters = [];

  LastStream(Stream<T> source) : _source = source {
    _sub = _source.listen((event) {
      _latest = event;
      _hasValue = true;
      // Complete all waiting futures
      _waiters.removeWhere((waiter) {
        if (!waiter.matches(event)) return false;
        waiter.completer.complete(event);
        return true;
      });
    });
  }

  void clean() {
    _latest = null;
    _hasValue = false;
  }

  /// Returns the latest matching value or waits for the next matching event.
  Future<T> get({Duration? timeout, bool Function(T)? where}) async {
    final matches = where ?? (_) => true;
    if (_hasValue && matches(_latest as T)) return _latest as T;

    final waiter = (completer: Completer<T>(), matches: matches);
    _waiters.add(waiter);

    if (timeout != null) {
      return waiter.completer.future.timeout(
        timeout,
        onTimeout: () {
          _waiters.remove(waiter);
          throw TimeoutException('No value received in $timeout');
        },
      );
    }

    return waiter.completer.future;
  }

  /// Dispose the listener and clear resources.
  Future<void> close() async {
    await _sub.cancel();
    for (final waiter in _waiters) {
      waiter.completer.completeError(StateError('Stream closed'));
    }
    _waiters.clear();
  }
}
