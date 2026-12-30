/// Purchase-success celebration (coins fountain + drawn checkmark) and
/// the insufficient-funds sheet with earn options. UI only: the success
/// overlay is shown by the host AFTER the server confirms a purchase;
/// the sheet only routes to host callbacks (wheel / missions).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'shop_models.dart';
import 'shop_widgets.dart';

/// Shows the success celebration. [messageAr] should describe what the
/// server actually granted (host-supplied). Resolves when dismissed.
Future<void> showPurchaseSuccess(
  BuildContext context, {
  required String messageAr,
  bool? reduceMotion,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: PQColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PQRadii.modal)),
        content: PurchaseSuccessView(
          messageAr: messageAr,
          reduceMotion: reduceMotion,
          onDone: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    ),
  );
}

/// The celebration itself (also usable inline). With reduced motion it
/// renders a static checkmark and a still row of coins.
class PurchaseSuccessView extends StatefulWidget {
  const PurchaseSuccessView({
    super.key,
    required this.messageAr,
    required this.onDone,
    this.reduceMotion,
  });

  final String messageAr;
  final VoidCallback onDone;
  final bool? reduceMotion;

  @override
  State<PurchaseSuccessView> createState() => _PurchaseSuccessViewState();
}

class _PurchaseSuccessViewState extends State<PurchaseSuccessView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (shopReducedMotion(context, widget.reduceMotion)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = shopReducedMotion(context, widget.reduceMotion);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'تم الشراء بنجاح',
          image: true,
          child: SizedBox(
            width: 220,
            height: 190,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _SuccessPainter(
                  progress: _controller.value,
                  still: reduced,
                ),
              ),
            ),
          ),
        ),
        const Text('تم الشراء بنجاح!',
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: PQColors.white)),
        const SizedBox(height: 6),
        Text(widget.messageAr,
            textAlign: TextAlign.center,
            style: const TextStyle(color: PQColors.muted)),
        const SizedBox(height: PQSpace.x4),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('shop-success-done'),
            onPressed: widget.onDone,
            child: const Text('رائع!'),
          ),
        ),
      ],
    );
  }
}

/// Deterministic coin fountain (seeded by index, no Random) plus a
/// checkmark stroke drawn over the second half of the animation.
class _SuccessPainter extends CustomPainter {
  _SuccessPainter({required this.progress, required this.still});
  final double progress;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.58);
    // Fountain coins.
    final coinPaint = Paint()..color = PQColors.gold;
    final rimPaint = Paint()
      ..color = const Color(0xFFD98E04)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < 26; i++) {
      final seed = (i * 37 % 100) / 100.0; // 0..0.99, stable
      final angle = -math.pi / 2 + (seed - 0.5) * 1.7;
      final speed = 0.55 + (i * 53 % 45) / 100.0;
      final t = still ? 0.55 : (progress * 1.15 - seed * 0.15).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final dist = size.height * 0.52 * speed * t;
      final pos = center +
          Offset(math.cos(angle) * dist,
              math.sin(angle) * dist + t * t * size.height * 0.34);
      final r = 7.0 - seed * 3;
      canvas.drawCircle(pos, r, coinPaint);
      canvas.drawCircle(pos, r, rimPaint);
    }
    // Success disc + checkmark.
    final discT = still ? 1.0 : (progress / 0.45).clamp(0.0, 1.0);
    final discRadius = 40 * Curves.easeOutBack.transform(discT);
    if (discRadius > 0) {
      canvas.drawCircle(
          center, discRadius, Paint()..color = PQColors.success);
    }
    final checkT = still
        ? 1.0
        : ((progress - 0.35) / 0.4).clamp(0.0, 1.0);
    if (checkT > 0) {
      final a = center + const Offset(-18, 2);
      final b = center + const Offset(-5, 15);
      final c = center + const Offset(20, -14);
      final path = Path()..moveTo(a.dx, a.dy);
      if (checkT < 0.4) {
        final p = Offset.lerp(a, b, checkT / 0.4)!;
        path.lineTo(p.dx, p.dy);
      } else {
        path.lineTo(b.dx, b.dy);
        final p = Offset.lerp(b, c, (checkT - 0.4) / 0.6)!;
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = PQColors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_SuccessPainter old) =>
      old.progress != progress || old.still != still;
}

/// Bottom sheet shown when the in-game balance cannot cover a price.
/// Earn options are host callbacks; this sheet grants nothing.
Future<void> showInsufficientFundsSheet(
  BuildContext context, {
  required ShopPrice price,
  required int balanceCoins,
  required int balanceGems,
  VoidCallback? onOpenWheel,
  VoidCallback? onOpenMissions,
  VoidCallback? onOpenShop,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: PQColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(PQRadii.modal)),
    ),
    builder: (sheetContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: InsufficientFundsSheet(
        price: price,
        balanceCoins: balanceCoins,
        balanceGems: balanceGems,
        onOpenWheel: onOpenWheel == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenWheel();
              },
        onOpenMissions: onOpenMissions == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenMissions();
              },
        onOpenShop: onOpenShop == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenShop();
              },
      ),
    ),
  );
}

class InsufficientFundsSheet extends StatelessWidget {
  const InsufficientFundsSheet({
    super.key,
    required this.price,
    required this.balanceCoins,
    required this.balanceGems,
    this.onOpenWheel,
    this.onOpenMissions,
    this.onOpenShop,
  });

  final ShopPrice price;
  final int balanceCoins;
  final int balanceGems;
  final VoidCallback? onOpenWheel;
  final VoidCallback? onOpenMissions;
  final VoidCallback? onOpenShop;

  @override
  Widget build(BuildContext context) {
    final missing = shortfall(price,
        balanceCoins: balanceCoins, balanceGems: balanceGems);
    final currency = price.kind == ShopPriceKind.gems
        ? ShopCurrency.gems
        : ShopCurrency.coins;
    final balance =
        currency == ShopCurrency.gems ? balanceGems : balanceCoins;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(PQSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.savings_outlined,
                size: 48, color: PQColors.gold),
            const SizedBox(height: PQSpace.x2),
            const Text('رصيدك لا يكفي',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: PQColors.white)),
            const SizedBox(height: 6),
            Text(
              'تحتاج ${price.amount} ${currency.pluralAr}، '
              'ورصيدك الحالي $balance، أي ينقصك $missing ${currency.pluralAr}.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.muted),
            ),
            const SizedBox(height: PQSpace.x4),
            const Text('اكسب المزيد مجانًا:',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: PQColors.white)),
            const SizedBox(height: PQSpace.x2),
            if (onOpenWheel != null)
              _EarnOption(
                key: const ValueKey('shop-earn-wheel'),
                icon: Icons.casino_rounded,
                titleAr: 'عجلة الحظ اليومية',
                subtitleAr: 'أدر العجلة واربح عملات وجوائز',
                onTap: onOpenWheel!,
              ),
            if (onOpenMissions != null)
              _EarnOption(
                key: const ValueKey('shop-earn-missions'),
                icon: Icons.flag_rounded,
                titleAr: 'المهام اليومية',
                subtitleAr: 'أكمل المهام واجمع المكافآت',
                onTap: onOpenMissions!,
              ),
            if (onOpenShop != null)
              _EarnOption(
                key: const ValueKey('shop-earn-shop'),
                icon: Icons.storefront_rounded,
                titleAr: 'حزم المتجر',
                subtitleAr: 'تصفّح حزم العملات والجواهر',
                onTap: onOpenShop!,
              ),
            const SizedBox(height: PQSpace.x2),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('لاحقًا'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EarnOption extends StatelessWidget {
  const _EarnOption({
    super.key,
    required this.icon,
    required this.titleAr,
    required this.subtitleAr,
    required this.onTap,
  });
  final IconData icon;
  final String titleAr;
  final String subtitleAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: PQColors.background,
      margin: const EdgeInsets.only(bottom: PQSpace.x2),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PQRadii.card)),
      child: ListTile(
        leading: Icon(icon, color: PQColors.gold, size: 30),
        title: Text(titleAr,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: PQColors.white)),
        subtitle:
            Text(subtitleAr, style: const TextStyle(color: PQColors.muted)),
        trailing: const Icon(Icons.chevron_left_rounded,
            color: PQColors.muted),
        onTap: onTap,
      ),
    );
  }
}
