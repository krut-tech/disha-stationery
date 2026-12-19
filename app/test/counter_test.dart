import 'package:disha_app/main.dart';
import 'package:disha_app/features/reports/export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app starts without live credentials', (tester) async {
    await tester.pumpWidget(const DishaApp());
    expect(find.textContaining('Supabase keys missing'),findsOneWidget);
  });
  test('HSN summary exports to both formats', () async {
    final report = {
      'bills': {'sale':118}, 'items': {'cost':50,'taxable_with_cost':100},
      'period':'Sample', 'gst':[{'rate':18,'taxable':100,'tax':18}],
      'hsn':[{'hsn':'9608','rate':18,'qty':1,'taxable':100,'tax':18}], 'top':[],
    };
    expect(reportRows(report).any((row)=>row.first=='9608'),isTrue);
    expect((await encodeReport({...report,'format':'xlsx'})).take(2),[80,75]);
    expect((await encodeReport({...report,'format':'pdf'})).take(4),[37,80,68,70]);
  });
}
