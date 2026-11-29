import 'dart:async';
import 'dart:collection';

class TaskPool {
  TaskPool(int concurrency)
    : assert(concurrency > 0),
      _concurrency = concurrency;

  int _concurrency;

  int get concurrency => _concurrency;

  final Queue<Completer<void>> _waiting = Queue();
  int _active = 0;

  int get activeCount => _active;

  int get pendingCount => _waiting.length;

  int get idleSlots =>
      _waiting.isEmpty ? (_concurrency - _active).clamp(0, _concurrency) : 0;

  void setConcurrency(int value) {
    assert(value > 0);
    if (value <= 0 || value == _concurrency) {
      return;
    }
    _concurrency = value;
    while (_active < _concurrency && _waiting.isNotEmpty) {
      _active++;
      _waiting.removeFirst().complete();
    }
  }

  Future<T> run<T>(Future<T> Function() task) async {
    if (_active >= _concurrency || _waiting.isNotEmpty) {
      final waiter = Completer<void>();
      _waiting.add(waiter);
      await waiter.future;
    } else {
      _active++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _active--;
      }
    }
  }
}
