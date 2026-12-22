import 'package:disha_app/data/alert_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
