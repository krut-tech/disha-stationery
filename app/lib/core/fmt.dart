/// Indian rupee format, e.g. 1234567 -> ₹12,34,567
String inr(num v) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  String out;
  if (s.length <= 3) {
    out = s;
  } else {
    final last3 = s.substring(s.length - 3);
    final rest = s.substring(0, s.length - 3);
    final b = StringBuffer();
    for (var i = 0; i < rest.length; i++) {
      if (i > 0 && (rest.length - i) % 2 == 0) b.write(',');
      b.write(rest[i]);
    }
    out = '$b,$last3';
  }
  return '${neg ? '-' : ''}₹$out';
}
