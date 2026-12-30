import 'package:flutter/material.dart';

import '../../core/guide_policy.dart';
import '../../core/life_motion_policy.dart';
import '../../core/theme.dart';
import '../../widgets/guide_mascot.dart';
import 'social_models.dart';

/// قطع مشتركة بين تبويبات مركز التواصل: صورة رمزية بالأحرف، نقطة
/// الاتصال، وحالة فارغة مع «نور» البومة المرشدة.

/// صورة رمزية مرسومة بالكود: أول حرف من الاسم على قرص ملوّن ثابت
/// لكل اسم (لا أصول صور ولا روابط خارجية).
class SocialAvatar extends StatelessWidget {
  const SocialAvatar({
    super.key,
    required this.name,
    this.isOnline = false,
    this.size = 48,
    this.highlight = false,
  });

  final String name;
  final bool isOnline;
  final double size;
  final bool highlight;

  static const _palette = [
    Color(0xFF8F3DF4),
    Color(0xFF23C41C),
    Color(0xFFFFBB31),
    Color(0xFFF76B87),
    Color(0xFF3DA9F4),
    Color(0xFFFF8A3D),
  ];

  Color get _color {
    var hash = 0;
    for (final unit in name.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _palette[hash % _palette.length];
  }

  String get _initial {
    final trimmed = name.trim();
    return trimmed.isEmpty
        ? '؟'
        : String.fromCharCode(trimmed.runes.first);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      explicitChildNodes: true,
      label: isOnline ? '$name، متصل الآن' : '$name، غير متصل',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _color.withValues(alpha: 0.28),
              border: Border.all(
                color: highlight ? PQColors.gold : _color,
                width: highlight ? 2.5 : 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              _initial,
              style: TextStyle(
                color: PQColors.white,
                fontSize: size * 0.42,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          PositionedDirectional(
            end: -1,
            bottom: -1,
            child: Container(
              width: size * 0.28,
              height: size * 0.28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline ? PQColors.success : PQColors.muted,
                border: Border.all(color: PQColors.background, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة سطح موحّدة للمركز.
class SocialCard extends StatelessWidget {
  const SocialCard({super.key, required this.child, this.highlight = false});

  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlight
              ? PQColors.gold.withValues(alpha: 0.8)
              : PQColors.white.withValues(alpha: 0.08),
          width: highlight ? 1.6 : 1,
        ),
      ),
      child: child,
    );
  }
}

/// شارة مستوى صغيرة: «مستوى ١٢».
class SocialLevelChip extends StatelessWidget {
  const SocialLevelChip({super.key, required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: PQColors.primary.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'مستوى ${socialArabicDigits(level)}',
        style: const TextStyle(color: PQColors.white, fontSize: 12),
      ),
    );
  }
}

/// حالة فارغة مع نور: رسالة دافئة وزر إجراء اختياري.
class SocialEmptyState extends StatelessWidget {
  const SocialEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.expression = GuideExpression.idle,
    this.quality = LifeQuality.full,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final GuideExpression expression;
  final LifeQuality quality;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GuideMascot(
              expression: expression,
              quality: quality,
              size: 96,
              semanticsLabel: 'نور، البومة المرشدة',
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PQColors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.muted, height: 1.5),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
