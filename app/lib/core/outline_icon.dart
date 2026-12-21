import 'package:flutter/material.dart';

/// Shared 24-unit outline grid. Keep the surrounding control's icon theme
/// (including disabled, selected and high-contrast foreground colours).
class OutlineIcon extends StatelessWidget {
  const OutlineIcon(this.icon, {super.key, this.size, this.color});
  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final path = _shapes[icon];
    if (path == null) return Icon(icon, size: size, color: color);
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final ink = color ?? theme.color ?? Theme.of(context).colorScheme.onSurface;
    final opacity = theme.opacity ?? 1;
    // Match Icon sizing even when the parent forces a larger tap target.
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: CustomPaint(
        size: Size.square(side),
        painter: _OutlinePainter(path, ink.withAlpha((ink.alpha * opacity).round())),
      ),
    );
  }
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter(this.path, this.color);
  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    canvas.save();
    canvas.translate((size.width-side)/2, (size.height-side)/2);
    canvas.scale(side / 24);
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = side < 20 ? 1.9 : 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => path != old.path || color != old.color;
}

Path _line(List<double> points) {
  final path = Path()..moveTo(points[0], points[1]);
  for (int i=2; i<points.length; i+=2) {
    path.lineTo(points[i], points[i+1]);
  }
  return path;
}

RRect _rect(double x, double y, double w, double h, [double radius=1.3]) =>
    RRect.fromRectAndRadius(Rect.fromLTWH(x,y,w,h), Radius.circular(radius));

final _home = _line([2.5,10, 12,2, 21.5,10, 21.5,21.5, 15,21.5,
  15,14, 9,14, 9,21.5, 2.5,21.5])..close();

final _receipt = _line([4,21.5, 4,2.5, 20,2.5, 20,21.5,
  17.3,19.4, 14.6,21.5, 12,19.4, 9.4,21.5, 6.7,19.4])
  ..close()
  ..moveTo(8,8)..lineTo(16,8)
  ..moveTo(8,12.5)..lineTo(15,12.5);

final _box = _line([2.5,7, 12,1.8, 21.5,7, 21.5,17, 12,22.2, 2.5,17])
  ..close()
  ..moveTo(2.5,7)..lineTo(12,12.2)..lineTo(21.5,7)
  ..moveTo(12,12.2)..lineTo(12,22.2);

final _bag = _line([4.5,7, 19.5,7, 21.5,20, 20.3,21.5, 3.7,21.5, 2.5,20])
  ..close()
  ..moveTo(8.3,9)..lineTo(8.3,5.9)
  ..cubicTo(8.3,.8,15.7,.8,15.7,5.9)..lineTo(15.7,9);

final _wallet = Path()
  ..moveTo(20,10)..lineTo(20,5)..quadraticBezierTo(20,3,18,3)
  ..lineTo(5,3)..cubicTo(1.5,3,1.5,7,5,7)..lineTo(18,7)
  ..quadraticBezierTo(21,7,21,10)..lineTo(21,11)
  ..moveTo(2.4,5)..lineTo(2.4,18)..quadraticBezierTo(2.4,21,5,21)
  ..lineTo(18,21)..quadraticBezierTo(21,21,21,18)..lineTo(21,17)
  ..addRRect(_rect(14,11,8,6,2))
  ..moveTo(17.2,14)..lineTo(17.4,14);

final _scan = _line([2,7, 2,3, 7,3])
  ..moveTo(17,3)..lineTo(22,3)..lineTo(22,7)
  ..moveTo(22,17)..lineTo(22,21)..lineTo(17,21)
  ..moveTo(7,21)..lineTo(2,21)..lineTo(2,17)
  ..moveTo(6,8.5)..lineTo(6,15.5)
  ..moveTo(9.5,8.5)..lineTo(9.5,15.5)
  ..moveTo(13,8.5)..lineTo(13,15.5)
  ..moveTo(15,8.5)..lineTo(15,15.5)
  ..moveTo(18,8.5)..lineTo(18,15.5);

final _grid = Path()
  ..addRRect(_rect(3,3,7,7))..addRRect(_rect(14,3,7,7))
  ..addRRect(_rect(3,14,7,7))..addRRect(_rect(14,14,7,7));

final _history = Path()
  ..moveTo(3,5)..lineTo(3,10)..lineTo(8,10)
  ..moveTo(3,10)..cubicTo(5,-.5,21,-.2,21,12)
  ..cubicTo(21,22,8,24,4,16)
  ..moveTo(12,7)..lineTo(12,12)..lineTo(16,14.5);

final _shapes = <IconData,Path>{
  Icons.home:_home, Icons.home_outlined:_home,
  Icons.receipt_long:_receipt, Icons.receipt_long_outlined:_receipt, Icons.receipt_outlined:_receipt,
  Icons.inventory_2:_box, Icons.inventory_2_outlined:_box,
  Icons.shopping_cart:_bag, Icons.shopping_cart_outlined:_bag, Icons.shopping_bag_outlined:_bag,
  Icons.menu_book_outlined:_wallet, Icons.account_balance_wallet_outlined:_wallet,
  Icons.wallet_outlined:_wallet, Icons.qr_code_scanner:_scan, Icons.qr_code_2:_scan,
  Icons.grid_view:_grid, Icons.grid_view_outlined:_grid,
  Icons.history:_history, Icons.history_rounded:_history,
  Icons.search:Path()..addOval(const Rect.fromLTWH(3,3,14,14))
    ..moveTo(15,15)..lineTo(21,21),
  Icons.view_list:Path()..addRRect(_rect(3,3,18,18,2))
    ..moveTo(3,9)..lineTo(21,9)..moveTo(3,15)..lineTo(21,15)
    ..moveTo(9,3)..lineTo(9,21),
  Icons.lock_outline:Path()..addRRect(_rect(4,10,16,11,2))
    ..moveTo(7,10)..lineTo(7,7)..cubicTo(7,1,17,1,17,7)..lineTo(17,10)
    ..moveTo(12,14)..lineTo(12,17),
  Icons.bar_chart:_line([3,3, 3,21, 22,21])
    ..moveTo(8,16)..lineTo(8,11)..moveTo(13,16)..lineTo(13,5)
    ..moveTo(18,16)..lineTo(18,8),
  Icons.person_outline:Path()..addOval(const Rect.fromLTWH(8,2.5,8,8))
    ..moveTo(4,21)..lineTo(4,19)..cubicTo(4,12,20,12,20,19)
    ..lineTo(20,21)..close(),
  Icons.payments_outlined:Path()..addRRect(_rect(2,5,20,14,2))
    ..addOval(const Rect.fromLTWH(9,9,6,6))
    ..moveTo(5.5,12)..lineTo(6,12)..moveTo(18,12)..lineTo(18.5,12),
};
