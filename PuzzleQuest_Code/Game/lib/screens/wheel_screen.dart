import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/ads_service.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../core/audio_service.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/pq_widgets.dart';
import '../features/haptics/haptics.dart' as mega_haptics;

/// Daily wheel of fortune (Arabic-first, RTL).
///
/// The server decides every prize: the free spin comes from
/// POST rewards/wheel/spin and an extra spin exists only after a verified
/// AdMob SSV callback (reward type wheel_extra_spin). This screen merely
/// animates the wheel to the segment index the server returned and reveals
/// the server prize; it never picks, sends or credits a prize locally.
class WheelScreen extends StatefulWidget {
  const WheelScreen({super.key, required this.session});
  final PuzzleSession session;
  @override State<WheelScreen> createState() => _WheelScreenState();
}

class _WheelScreenState extends State<WheelScreen>
    with SingleTickerProviderStateMixin {
  PuzzleSession get s => widget.session;
  late final AnimationController _spinController;
  Animation<double>? _spinAnimation;
  double _angle = 0;
  Map<String, dynamic> _state = {};
  bool _loading = true, _busy = false;
  String? _error, _reveal, _pendingRequestId;

  @override void initState() {
    super.initState();
    _spinController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 4200))
      ..addListener(() {
        final value = _spinAnimation?.value;
        if (value != null && mounted) {
          setState(() => _angle = value);
          // One soft tick per segment crossed (throttled in the service).
          unawaited(mega_haptics.HapticsService.instance.wheelAngle(
              angleRadians: value, segmentCount: _segments.length));
        }
      });
    unawaited(_load());
  }

  @override void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _segments =>
      arr(_state['segments']).map(obj).toList();
  bool get _freeAvailable => _state['free_spin_available'] == true;
  Map<String, dynamic> get _extra => obj(_state['extra_spins']);
  bool get _extraAvailable => _extra['available'] == true;

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await s.api.get('rewards/wheel');
      if (!mounted) return;
      setState(() { _state = data; _loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = s.tr('تعذر تحميل عجلة الحظ. تحقق من الاتصال وحاول مجددًا.',
            'Could not load the wheel. Check your connection and retry.');
      });
    }
  }

  String _prizeText(Map<String, dynamic> prize) {
    final coins = number(prize['coins']), hints = number(prize['hints']);
    final parts = <String>[
      if (coins > 0) s.tr('$coins عملة', '$coins coins'),
      if (hints > 0) s.tr('$hints تلميح', '$hints hints'),
    ];
    return parts.join(' + ');
  }

  /// Animate so the server-chosen segment stops under the top pointer.
  Future<void> _animateTo(int segmentIndex) async {
    final count = math.max(1, _segments.length);
    final sweep = 2 * math.pi / count;
    final target = (-(segmentIndex + 0.5) * sweep) % (2 * math.pi);
    var delta = (target - _angle) % (2 * math.pi);
    if (delta < 0) delta += 2 * math.pi;
    final turns = s.reduceMotion ? 0 : 5;
    final end = _angle + turns * 2 * math.pi + delta;
    _spinController.duration = s.reduceMotion
        ? const Duration(milliseconds: 350)
        : const Duration(milliseconds: 4200);
    _spinAnimation = Tween<double>(begin: _angle, end: end).animate(
        CurvedAnimation(parent: _spinController, curve: Curves.easeOutCubic));
    _spinController.reset();
    unawaited(PqAudio.instance.playSfx(PqSfx.wheelSpin));
    await _spinController.forward();
    _angle = end % (2 * math.pi);
  }

  Future<void> _revealSpin(Map<String, dynamic> spin) async {
    // Covers both the free spin and the SSV-verified extra spin.
    s.trackAnalytics('wheel_spin');
    final prize = obj(spin['prize']);
    await _animateTo(number(prize['segment_index']));
    if (!mounted) return;
    unawaited(PqAudio.instance.playSfx(PqSfx.wheelWin));
    unawaited(PqAudio.instance.playSfx(PqSfx.coin));
    unawaited(mega_haptics.HapticsService.instance
        .wheelPrize(bigPrize: number(prize['coins']) >= 500));
    setState(() => _reveal = s.tr(
        'مبروك! ربحت ${_prizeText(prize)}',
        'Congratulations! You won ${_prizeText(prize)}'));
    unawaited(s.refreshPlayer().catchError((_) {}));
  }

  Future<void> _freeSpin() async {
    if (_busy || !_freeAvailable || s.offline) return;
    setState(() { _busy = true; _reveal = null; _error = null; });
    try {
      final spin = await s.api.post('rewards/wheel/spin');
      if (!mounted) return;
      if (spin['state'] is Map) setState(() => _state = obj(spin['state']));
      await _revealSpin(spin);
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message == 'wheel_free_spin_used'
          ? s.tr('استخدمت لفتك المجانية اليوم. عد غدًا!',
              'You already used today\'s free spin. Come back tomorrow!')
          : s.tr('تعذرت اللفة. حاول مجددًا.', 'Spin failed. Please retry.'));
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            s.tr('تعذرت اللفة. حاول مجددًا.', 'Spin failed. Please retry.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Extra spin: rewarded ad first, prize only from the server after SSV.
  Future<void> _extraSpin() async {
    if (_busy || s.offline) return;
    setState(() { _busy = true; _reveal = null; _error = null; });
    try {
      if (_pendingRequestId != null) {
        await _checkPending();
        return;
      }
      if (!_extraAvailable) return;
      final result = await RewardedAdsService(s).showRewarded(
          attemptId: '${_extra['attempt_id']}',
          kind: 'wheel_extra_spin');
      if (!mounted) return;
      if (result['confirmed'] == true) {
        await _showExtraPrize('${result['reward_request_id']}');
      } else if (result['verification_pending'] == true) {
        setState(() {
          _pendingRequestId = '${result['reward_request_id']}';
          _error = s.tr(
              'جارٍ تأكيد الإعلان من الخادم. اضغط للتحقق دون مشاهدة إعلان آخر.',
              'Server is confirming the ad. Tap to check without watching another ad.');
        });
      } else if (result['test_ad'] == true) {
        setState(() => _error = s.tr(
            'إعلان تجريبي: لا تُمنح لفة إضافية في وضع الاختبار.',
            'Test ad: no extra spin is granted in test mode.'));
      } else {
        setState(() => _error = s.tr(
            'لم يكتمل الإعلان، فلم تُمنح لفة إضافية.',
            'The ad was not completed, so no extra spin was granted.'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = s.tr(
            'تعذر عرض إعلان المكافأة. حاول لاحقًا.',
            'Unable to show the rewarded ad. Please try later.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkPending() async {
    final requestId = _pendingRequestId!;
    final response = await s.api.get('ads/requests/$requestId');
    if (!mounted) return;
    if (obj(response['request'])['state'] == 'granted') {
      _pendingRequestId = null;
      await _showExtraPrize(requestId);
    } else {
      setState(() => _error = s.tr(
          'ما زال التأكيد قيد الانتظار. حاول التحقق بعد قليل.',
          'Confirmation is still pending. Check again shortly.'));
    }
  }

  Future<void> _showExtraPrize(String requestId) async {
    await _load();
    if (!mounted) return;
    final spin = arr(_state['today_spins']).map(obj).firstWhere(
        (e) => e['reward_request_id']?.toString() == requestId,
        orElse: () => obj(_state['last_spin']));
    if (spin.isNotEmpty) await _revealSpin(spin);
  }

  @override Widget build(BuildContext context) {
    final streak = number(_state['streak_days']);
    final nextStreak = number(_state['next_streak_day'], 1);
    final extraUsed = number(_extra['used_today']);
    final extraMax = number(_extra['max_per_day']);
    return Directionality(
      textDirection: s.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tr('عجلة الحظ اليومية', 'Daily Wheel of Fortune'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.gold,
                  fontWeight: FontWeight.bold, fontSize: 24)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.local_fire_department_rounded,
                color: PQColors.gold, size: 22),
            const SizedBox(width: 6),
            Text(_freeAvailable
                ? s.tr('سلسلة $streak يوم — لفة اليوم هي اليوم $nextStreak',
                    '$streak-day streak — today\'s spin is day $nextStreak')
                : s.tr('سلسلة $streak يوم متتالٍ',
                    '$streak consecutive days'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          Text(s.tr('تُصفَّر السلسلة إذا فاتك يوم، وتكبر الجوائز مع استمرارها.',
              'Missing a day resets the streak; prizes grow as it continues.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PQColors.muted, fontSize: 12)),
          const SizedBox(height: 16),
          Center(child: SizedBox(
            width: 300, height: 300,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(
                size: const Size(300, 300),
                painter: _WheelPainter(
                    segments: _segments, angle: _angle, arabic: s.arabic),
              ),
              const Positioned(top: 0,
                  child: Icon(Icons.arrow_drop_down_rounded,
                      color: PQColors.gold, size: 44)),
              Container(
                width: 64, height: 64,
                decoration: const BoxDecoration(
                    color: PQColors.surface, shape: BoxShape.circle),
                child: const Icon(Icons.casino_rounded,
                    color: PQColors.gold, size: 30),
              ),
            ]),
          )),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: PQColors.gold))
          else if (_state['enabled'] != true)
            PQEmpty(text: s.tr('عجلة الحظ غير متاحة حاليًا.',
                'The wheel is not available right now.'), retry: _load)
          else ...[
            if (_reveal != null) ...[
              Text(_reveal!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.success,
                      fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 12),
            ],
            if (_error != null) ...[
              Text(_error!, textAlign: TextAlign.center,
                  style: const TextStyle(color: PQColors.danger)),
              const SizedBox(height: 12),
            ],
            PQAction(
              label: _freeAvailable
                  ? s.tr('لفّ مجانًا', 'Spin for free')
                  : s.tr('استخدمت لفة اليوم المجانية',
                      'Today\'s free spin used'),
              loading: _busy,
              onPressed: _freeAvailable && !_busy && !s.offline
                  ? _freeSpin : null,
            ),
            const SizedBox(height: 10),
            PQAction(
              outlined: true,
              icon: Icons.play_circle_fill_rounded,
              label: _pendingRequestId != null
                  ? s.tr('تحقق من تأكيد الإعلان', 'Check ad confirmation')
                  : s.tr('لفة إضافية مقابل إعلان مكافأة ($extraUsed/$extraMax)',
                      'Extra spin for a rewarded ad ($extraUsed/$extraMax)'),
              loading: _busy,
              onPressed: (_extraAvailable || _pendingRequestId != null) &&
                      !_busy && !s.offline ? _extraSpin : null,
            ),
            if (!_freeAvailable && !_extraAvailable && _pendingRequestId == null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(s.tr('عد غدًا بعد منتصف الليل بتوقيت UTC للحفاظ على سلسلتك.',
                    'Come back tomorrow after midnight UTC to keep your streak.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: PQColors.muted, fontSize: 12)),
              ),
          ],
        ]),
      ),
    );
  }
}

/// Original drawn wheel: alternating approved-token segments with the
/// server-provided prize labels. No external artwork.
class _WheelPainter extends CustomPainter {
  const _WheelPainter(
      {required this.segments, required this.angle, required this.arabic});
  final List<Map<String, dynamic>> segments;
  final double angle;
  final bool arabic;

  static const _palette = [
    PQColors.primary, PQColors.surface, PQColors.gold, PQColors.purple,
    PQColors.actionGreen, PQColors.surface, PQColors.danger, PQColors.primary,
  ];

  @override void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final count = math.max(1, segments.length);
    final sweep = 2 * math.pi / count;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < count; i++) {
      final start = -math.pi / 2 + angle + i * sweep;
      canvas.drawArc(rect, start, sweep, true,
          Paint()..color = _palette[i % _palette.length]);
      canvas.drawArc(rect, start, sweep, true,
          Paint()
            ..color = PQColors.white.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      if (i >= segments.length) continue;
      final prize = segments[i];
      final coins = number(prize['coins']), hints = number(prize['hints']);
      final label = coins > 0
          ? (arabic ? '$coins عملة' : '$coins')
          : (arabic ? '$hints تلميح' : '$hints hint');
      final painter = TextPainter(
        text: TextSpan(text: label, style: const TextStyle(
            color: PQColors.white, fontSize: 13, fontWeight: FontWeight.bold)),
        textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(start + sweep / 2);
      painter.paint(canvas,
          Offset(radius * 0.55 - painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(center, radius,
        Paint()
          ..color = PQColors.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
  }

  @override bool shouldRepaint(_WheelPainter old) =>
      old.angle != angle || old.segments != segments || old.arabic != arabic;
}
