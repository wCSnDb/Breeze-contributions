import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/ui.dart';

class MarkUnreadIcon extends StatelessWidget {
  const MarkUnreadIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return SizedBox.square(
      dimension: theme.size ?? 24,
      child: CustomPaint(painter: _BookPainter(theme.color ?? context.calm.text2, context.calm.accent)),
    );
  }
}

class _BookPainter extends CustomPainter {
  const _BookPainter(this.stroke, this.dot);

  final Color stroke;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final book = Path()
      ..moveTo(14.2, 3.5)
      ..lineTo(7, 3.5)
      ..arcToPoint(const Offset(4.5, 6), radius: const Radius.circular(2.5), clockwise: false)
      ..lineTo(4.5, 18.7)
      ..moveTo(19, 8.3)
      ..lineTo(19, 16.5)
      ..lineTo(6.75, 16.5)
      ..arcToPoint(const Offset(6.75, 21), radius: const Radius.circular(2.25), clockwise: false)
      ..lineTo(19, 21)
      ..moveTo(18, 16.5)
      ..lineTo(18, 21);
    canvas.drawPath(book, Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(const Offset(19, 3.5), 2.55, Paint()..color = dot);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BookPainter old) => old.stroke != stroke || old.dot != dot;
}
