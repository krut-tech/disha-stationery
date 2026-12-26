import 'dart:async';
import 'dart:io';
import 'package:disha_app/data/alert_delivery.dart';
import 'package:disha_app/data/alert_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('A collection or refill does not repeat a shrinking warning',(){
    final old={'day':'today','low':4,'due':2};
    expect(changes(old,{'day':'today','low':2,'due':1,'payment':10,'stock':2}),
        {'payment','stock'});
    expect(changes(old,{'day':'today','low':5,'due':3}),{'low','due'});
  });
  test('Burst during delivery rechecks once with the latest pending state', () async {
    final blocked=Completer<void>();
    final calls=<(bool,bool?)>[];
    final runner=AlertRunner((ask,pending)async{
      calls.add((ask,pending));
      await blocked.future;
    });
    final done=runner.request();
    runner.request(ask:true,pending:true);
    runner.request(pending:false);
    runner.request();
    blocked.complete();
    await done;
    expect(calls,[(false,null),(true,false)]);
  });

  test('Two notification engines cannot consume the same checkpoint',()async{
    final dir=await Directory.systemTemp.createTemp('alerts_test');
    addTearDown(()=>dir.delete(recursive:true));
    final lock=File('${dir.path}/shared.lock');
    var checkpoint=0,shown=0;
    Future<void> read() => withAlertLock(lock,()async{
      final start=checkpoint;
      await Future<void>.delayed(const Duration(milliseconds:20));
      if(start==0)shown++;
      checkpoint=1;
    });
    await Future.wait([read(),read()]);
    expect(shown,1);
    await expectLater(withAlertLock(lock,()async{throw StateError('offline');}),throwsStateError);
    expect(await lock.exists(),isFalse);
  });

  test('Retry aggregates only the failed channel and replaces stale reminders',(){
    expect(retryAlert('orders',{'orders':1,'orderTotal':10,'sale':65},
      {'orders':2,'orderTotal':50}),{'orders':3,'orderTotal':60});
    expect(retryAlert('sale',{'sale':0},{'sale':50}),{'sale':50});
    expect(retryAlert('due',{'due':2},{'due':5}),{'due':2});
  });
  test('All eleven categories respect staff permissions and MFA', () {
    expect(labels.length, 11);
    expect(
      labels.keys.where((k) => visibleAlert(k, {'role': 'owner'})),
      hasLength(11),
    );
    expect(
      labels.keys
          .where(
            (k) => visibleAlert(k, {
              'role': 'staff',
              'features': ['stock'],
            }),
          )
          .toSet(),
      {'stock', 'low', 'sync', 'login'},
    );
    expect(
      visibleAlert('approval', {'role': 'owner', 'challenge': 'otp'}),
      false,
    );
    expect(
      visibleAlert('backup', {
        'role': 'staff',
        'features': ['reports'],
      }),
      false,
    );
  });
  test('One reminder per shop day, independent of activity events', () {
    final state = {
      'day': '2026-12-22',
      'low': 3,
      'due': 2,
      'summary': 700,
      'approval': 1,
      'reviewAt': 'a',
      'backup': '2026-12-22',
      'late': false,
    };
    expect(changes({}, state), {'low', 'due', 'approval', 'summary', 'backup'});
    final last = checkpoint(state);
    expect(changes(last, state), isEmpty);
    expect(
      changes(last, {
        ...state,
        'stock': 1,
        'payment': 50,
        'sale': 100,
        'orders': 1,
        'login': 1,
        'reviewAt': 'b',
      }),
      {'stock', 'payment', 'orders', 'sale', 'login', 'approval'},
    );
    expect(changes(last, {...state, 'day': '2026-12-23', 'late': true}), {
      'low',
      'due',
      'approval',
      'summary',
      'backup',
    });
    expect(last.containsKey('summary'), false);
  });
  test(
    'Amounts and localised alerts never include session or customer data',
    () {
      for (final lang in ['en', 'gu', 'hi']) {
        for (final key in labels.keys) {
          final msg = alertBody(key, {
            key: 1,
            'customer': 'Private',
            'session': 'Secret',
          }, lang);
          expect(msg, isNotEmpty);
          expect(msg, isNot(contains('Private')));
          expect(msg, isNot(contains('Secret')));
        }
      }
      expect(alertBody('payment', {'payment': 32.5}, 'gu'), '₹32.50');
    },
  );
}
