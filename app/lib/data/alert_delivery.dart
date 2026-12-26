import 'dart:async';
import 'dart:io';

/// Keep the newest queue status and retain a permission request while an
/// earlier fetch is in flight. A burst requires just one follow-up check.
class AlertRunner {
  AlertRunner(this.check);
  final Future<void> Function(bool, bool?) check;
  Completer<void>? _running;
  bool _queued = false, _ask = false;
  bool? _pending;

  Future<void> request({bool ask = false, bool? pending}) {
    _queued = true;
    _ask = _ask || ask;
    _pending = pending ?? _pending;
    final active = _running;
    if (active != null) return active.future;
    final done = _running = Completer<void>();
    unawaited(_drain(done));
    return done.future;
  }

  Future<void> _drain(Completer<void> done) async {
    try {
      while (_queued) {
        final ask = _ask, pending = _pending;
        _ask = _queued = false;
        _pending = null;
        await check(ask, pending);
      }
      done.complete();
    } catch (error, stack) {
      done.completeError(error, stack);
    } finally {
      _running = null;
    }
  }
}

/// Android WorkManager and the activity use separate Flutter engines.
/// Exclusive creation, unlike a Dart static flag, coordinates both engines.
Future<void> withAlertLock(File lock, Future<void> Function() work) async {
  final watch = Stopwatch()..start();
  while (true) {
    try {
      await lock.create(exclusive:true);
      break;
    } on FileSystemException {
      if (watch.elapsed > const Duration(seconds: 18)) {
        throw TimeoutException('Notification check in progress');
      }
      final info = await lock.stat();
      if (info.type == FileSystemEntityType.file &&
          DateTime.now().difference(info.modified) > const Duration(minutes: 2)) {
        try { await lock.delete(); } on FileSystemException { /* Already released. */ }
      }
      await Future<void>.delayed(const Duration(milliseconds: 125));
    }
  }
  try {
    await work();
  } finally {
    await lock.delete();
  }
}
