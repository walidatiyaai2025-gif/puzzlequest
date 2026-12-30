/// Piggy bank: fill-level illustration + crack-open animation.
///
/// UI only. Tapping claim invokes the host callback, which must ask the
/// server to settle the bank; the crack animation plays only after the
/// callback reports success (`true`). A `false` result (server refusal,
/// payment cancelled, …) leaves the bank intact. Nothing is granted here.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'shop_models.dart';
import 'shop_widgets.dart';

class PiggyBankWidget extends StatefulWidget {
  const PiggyBankWidget({
    super.key,
    required this.state,
    required this.onClaim,
    this.reduceMotion,
  });

  final PiggyBankState state;

  /// Host settles the claim with the server/store. Return true only when
  /// the server confirmed; then the crack-open animation plays.
  final Future<bool> Function() onClaim;
  final bool? reduceMotion;

  @override
  State<PiggyBankWidget> createState() => _PiggyBankWidgetState();
}

class _PiggyBankWidgetState extends State<PiggyBankWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _crack = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _busy = false;
  bool _claimedLocally = false;

  bool get _claimed => widget.state.alreadyClaimed || _claimedLocally;

  @override
  void dispose() {
    _crack.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    if (_busy || _claimed || !widget.state.canClaim) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      ok = await widget.onClaim();
    } catch (_) {
      ok = false; // Host surfaces its own error; bank stays intact.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _claimedLocally = true;
    });
    if (ok) {
      if (shopReducedMotion(context, widget.reduceMotion)) {
        _crack.value = 1;
      } else {
        await _crack.forward(from: 0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final percent = (state.fillFraction * 100).round();
    return Container(
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
        border: Border.all(
            color: state.isFull ? PQColors.gold : PQColors.primary,
            width: state.isFull ? 2 : 1),
      ),
      padding: const EdgeInsets.all(PQSpace.x4),
      child: Row(
        children: [
          Semantics(
            label: _claimed
                ? 'حصّالة مفتوحة'
                : 'حصّالة ممتلئة بنسبة $percent بالمئة',
            image: true,
            child: AnimatedBuilder(
              animation: _crack,
              builder: (context, _) => CustomPaint(
                size: const Size(104, 104),
                painter: _PiggyPainter(
                  fill: _claimed ? 0 : state.fillFraction,
                  crack: _claimed ? math.max(_crack.value, 0.001) : 0,
                ),
              ),
            ),
          ),
          const SizedBox(width: PQSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _claimed ? 'تم فتح الحصّالة' : 'حصّالة العملات',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: PQColors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  _claimed
                      ? 'أُضيفت العملات إلى رصيدك بعد تأكيد الخادم.'
                      : 'تُحفظ فيها عملات إضافية أثناء اللعب. '
                          'فيها الآن ${state.storedCoins} من ${state.capacity} عملة.',
                  style: const TextStyle(color: PQColors.muted),
                ),
                const SizedBox(height: PQSpace.x2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _claimed ? 0 : state.fillFraction,
                    minHeight: 10,
                    backgroundColor: PQColors.background,
                    valueColor:
                        const AlwaysStoppedAnimation(PQColors.gold),
                  ),
                ),
                const SizedBox(height: PQSpace.x2),
                if (!_claimed)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey('shop-piggy-claim'),
                      onPressed:
                          (_busy || !state.canClaim) ? null : _claim,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2))
                          : const Icon(Icons.lock_open_rounded),
                      label: Text(
                        state.claimPrice == null
                            ? 'افتح الحصّالة'
                            : 'افتح الحصّالة — ${state.claimPrice!.displayAr}',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stylised piggy: round body, ear, snout, coin slot; gold fill rises
/// with [fill]; jagged crack lines + split halves grow with [crack].
class _PiggyPainter extends CustomPainter {
  _PiggyPainter({required this.fill, required this.crack});
  final double fill;
  final double crack;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 4);
    final radius = size.width * 0.36;
    // Shake while cracking (first half), then halves split apart.
    final shake = crack > 0 && crack < 0.5
        ? math.sin(crack * math.pi * 10) * 3 * (1 - crack * 2)
        : 0.0;
    final split = crack <= 0.5 ? 0.0 : (crack - 0.5) * 2 * 12;

    void half(bool left) {
      canvas.save();
      canvas.translate(
          center.dx + shake + (left ? -split : split), center.dy);
      canvas.clipRect(Rect.fromLTRB(
          left ? -radius - 14 : 0, -radius - 16, left ? 0 : radius + 14,
          radius + 16));
      canvas.translate(-center.dx, -center.dy);
      _drawPig(canvas, center, radius);
      canvas.restore();
    }

    if (crack > 0) {
      half(true);
      half(false);
      _drawCrack(canvas, center, radius);
      _drawBurstCoins(canvas, center, radius);
    } else {
      _drawPig(canvas, center, radius);
    }
  }

  void _drawPig(Canvas canvas, Offset center, double radius) {
    final body = Paint()..color = const Color(0xFFF2A7C3);
    final dark = Paint()..color = const Color(0xFFD96C9B);
    // Legs + ear + tail.
    for (final dx in [-0.55, 0.45]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: center + Offset(radius * dx, radius * 0.95),
              width: radius * 0.34,
              height: radius * 0.4),
          const Radius.circular(6),
        ),
        dark,
      );
    }
    canvas.drawCircle(
        center + Offset(-radius * 0.55, -radius * 0.8), radius * 0.3, dark);
    // Body.
    canvas.drawCircle(center, radius, body);
    // Gold fill clipped inside the body.
    if (fill > 0) {
      canvas.save();
      canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: center, radius: radius)));
      final level = center.dy + radius - (radius * 2 * fill);
      canvas.drawRect(
        Rect.fromLTRB(center.dx - radius, level, center.dx + radius,
            center.dy + radius),
        Paint()..color = PQColors.gold.withValues(alpha: 0.85),
      );
      canvas.restore();
    }
    // Snout + eye + coin slot.
    canvas.drawOval(
      Rect.fromCenter(
          center: center + Offset(radius * 0.78, radius * 0.1),
          width: radius * 0.55,
          height: radius * 0.45),
      dark,
    );
    canvas.drawCircle(center + Offset(radius * 0.35, -radius * 0.35),
        radius * 0.09, Paint()..color = PQColors.background);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: center + Offset(0, -radius * 0.92),
            width: radius * 0.7,
            height: 5),
        const Radius.circular(3),
      ),
      Paint()..color = PQColors.background,
    );
    // A coin dropping in when there is room.
    if (fill < 1) {
      canvas.drawCircle(center + Offset(0, -radius * 1.25), radius * 0.22,
          Paint()..color = PQColors.gold);
    }
  }

  void _drawCrack(Canvas canvas, Offset center, double radius) {
    final progress = (crack * 2).clamp(0.0, 1.0);
    final points = <Offset>[
      center + Offset(0, -radius),
      center + Offset(-radius * 0.25, -radius * 0.55),
      center + Offset(radius * 0.2, -radius * 0.15),
      center + Offset(-radius * 0.2, radius * 0.3),
      center + Offset(radius * 0.1, radius * 0.7),
      center + Offset(0, radius),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    final segments = (points.length - 1) * progress;
    for (var i = 1; i < points.length; i++) {
      if (i <= segments.floor()) {
        path.lineTo(points[i].dx, points[i].dy);
      } else if (i - 1 < segments) {
        final t = segments - (i - 1);
        final p = Offset.lerp(points[i - 1], points[i], t)!;
        path.lineTo(p.dx, p.dy);
        break;
      } else {
        break;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = PQColors.background
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawBurstCoins(Canvas canvas, Offset center, double radius) {
    if (crack <= 0.5) return;
    final t = (crack - 0.5) * 2;
    final paint = Paint()..color = PQColors.gold;
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + (i - 4.5) * 0.32;
      final dist = radius * (0.4 + t * 1.1);
      final pos = center +
          Offset(math.cos(angle) * dist,
              math.sin(angle) * dist + t * t * radius * 0.7);
      canvas.drawCircle(pos, 5 * (1 - t * 0.4), paint);
    }
  }

  @override
  bool shouldRepaint(_PiggyPainter old) =>
      old.fill != fill || old.crack != crack;
}
