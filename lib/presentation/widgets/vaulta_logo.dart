import 'package:material_ui/material_ui.dart';

/// Vaulta brand mark rendered from the app's launcher icon asset with a vector
/// fallback if the asset cannot be loaded.
class VaultaLogo extends StatelessWidget {
  const VaultaLogo({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Vaulta logo',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset(
          'assets/images/vaulta_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => CustomPaint(
            size: Size.square(size),
            painter: const _VaultaLogoFallbackPainter(),
          ),
        ),
      ),
    );
  }
}

class _VaultaLogoFallbackPainter extends CustomPainter {
  const _VaultaLogoFallbackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.width * 0.24),
    );

    final bgPaint = Paint()..color = const Color(0xFF0E1A34);
    canvas.drawRRect(rrect, bgPaint);

    final w = size.width;
    final h = size.height;
    final vPath = Path()
      ..moveTo(w * 0.26, h * 0.28)
      ..lineTo(w * 0.50, h * 0.74)
      ..lineTo(w * 0.74, h * 0.28);

    final vPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.14
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF2878F0);
    canvas.drawPath(vPath, vPaint);
  }

  @override
  bool shouldRepaint(_VaultaLogoFallbackPainter oldDelegate) => false;
}
