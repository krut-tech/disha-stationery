import 'package:disha_app/features/billing/bill_calc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invoice words preserve paise and Indian grouping', () {
    expect(rupeesInWords(150.75), 'Rupees One Hundred Fifty and Seventy Five Paise Only');
    expect(rupeesInWords(0.05), 'Rupees Zero and Five Paise Only');
    expect(rupeesInWords(100000), 'Rupees One Lakh Only');
    expect(rupeesInWords(0), 'Rupees Zero Only');
  });
}
