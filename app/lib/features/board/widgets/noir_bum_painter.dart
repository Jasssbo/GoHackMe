import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/graphics/graphics_settings_provider.dart';
import 'board_environment_events.dart';
import 'board_scene_dynamics.dart';
import 'noir_steam_bums.dart';

/// Sampled 3D pose for a [NoirSteamBum] along its path or resting spot.
typedef NoirBumSampledPose = ({
  double bx,
  double by,
  double groundZ,
  double hopZ,
  double lookBx,
  double lookBy,
  bool isHopping,
});

/// Chalk-and-ASCII stickman renderer for Noir City steam bums.
class NoirBumPainter {
  NoirBumPainter._();

  static final Paint _outlinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static final Paint _inkPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Map<String, TextPainter> _asciiCache = {};
  static const _coatPalette = [
    Color(0xFF5D6652),
    Color(0xFF735646),
    Color(0xFF565E70),
  ];

  static void paintBum(
    Canvas canvas,
    BoardCamera3D cam,
    BoardEventRenderContext ctx,
    NoirSteamBum bum,
    NoirBumSampledPose pose,
    double alpha,
  ) {
    final foot = ctx.proj(pose.bx, pose.by, pose.groundZ + pose.hopZ);
    final shadow = ctx.proj(pose.bx, pose.by, pose.groundZ);
    final ahead = ctx.proj(pose.lookBx, pose.lookBy, pose.groundZ);
    final dir = (ahead.dx - shadow.dx) >= 0 ? 1.0 : -1.0;

    final localScale = cam.scaleAt(pose.bx, pose.by, pose.groundZ);
    final h = math.max(11.0, localScale * 0.50);
    final ink = quantizeColor(const Color(0xFFC6CBD6), ctx.bitDepth)
        .withValues(alpha: alpha);
    final outline = const Color(0xFF05060A).withValues(alpha: 0.94 * alpha);
    final coat = quantizeColor(_coatPalette[bum.variant % 3], ctx.bitDepth)
        .withValues(alpha: alpha);
    final strokeW = math.max(1.4, h * 0.085);
    final headR = math.max(2.1, h * 0.13);

    final isSleeping =
        bum.phase == BumPhase.resting && bum.currentActivity == BumActivity.sleep;
    final shadScale = (1.0 - pose.hopZ * 0.9).clamp(0.55, 1.0);
    final shadRx = math.max(3.0, h * (isSleeping ? 0.42 : 0.25) * shadScale);
    _fillPaint.color = const Color(0xFF000000).withValues(alpha: 0.42 * alpha);
    canvas.drawOval(
      Rect.fromCenter(center: shadow, width: shadRx * 2, height: shadRx * 0.9),
      _fillPaint,
    );

    if (bum.phase == BumPhase.resting) {
      _paintRestingPose(
        canvas,
        bum: bum,
        foot: foot,
        dir: dir,
        h: h,
        headR: headR,
        strokeW: strokeW,
        ink: ink,
        outline: outline,
        coat: coat,
        bitDepth: ctx.bitDepth,
        alpha: alpha,
      );
      return;
    }

    final frame = (bum.travelDist * 4.5).floor() & 3;
    final bob = pose.isHopping ? 0.0 : (frame.isOdd ? h * 0.05 : 0.0);
    final hip = Offset(foot.dx, foot.dy - h * 0.34 - bob);
    final neck = Offset(hip.dx + dir * h * 0.16, hip.dy - h * 0.33);
    final headC = Offset(neck.dx + dir * h * 0.05, neck.dy - headR * 1.1);
    final stride = pose.isHopping
        ? 0.14
        : (frame == 0 ? 0.16 : (frame == 2 ? -0.16 : 0.04));
    final legA1 = hip + Offset(dir * h * stride * 0.6, h * 0.17);
    final legA2 = foot + Offset(dir * h * stride, pose.isHopping ? -h * 0.08 : 0);
    final legB1 = hip + Offset(-dir * h * stride * 0.6, h * 0.16);
    final legB2 = foot + Offset(-dir * h * stride, frame == 1 ? -h * 0.06 : 0);
    final shoulder = Offset.lerp(hip, neck, 0.80)!;
    final handF = shoulder + Offset(dir * h * 0.14, h * 0.18);
    final handB = shoulder + Offset(-dir * h * 0.12, h * 0.18);

    void drawWalk(Paint p) {
      canvas.drawLine(shoulder, handB, p);
      canvas.drawLine(hip, legA1, p);
      canvas.drawLine(legA1, legA2, p);
      canvas.drawLine(hip, legB1, p);
      canvas.drawLine(legB1, legB2, p);
      canvas.drawLine(hip, neck, p);
      canvas.drawCircle(headC, headR, p);
      canvas.drawLine(shoulder, handF, p);
    }

    _drawOutlined(canvas, drawWalk, headC, headR, strokeW, ink, outline);
    _drawCoatAndBeanie(
      canvas,
      hip: hip,
      neck: neck,
      headC: headC,
      headR: headR,
      dir: dir,
      h: h,
      coat: coat,
      strokeW: strokeW,
      drawBindle: bum.variant == 2,
    );
    if (bum.startledTimer > 0.0) {
      _paintAscii(
        canvas,
        '!',
        Offset(headC.dx, headC.dy - headR * 2.3),
        color: quantizeColor(const Color(0xFFC82D44), ctx.bitDepth)
            .withValues(alpha: alpha),
        fontSize: math.max(7.5, h * 0.34),
        bitDepth: ctx.bitDepth,
      );
    }
  }

  static void _paintRestingPose(
    Canvas canvas, {
    required NoirSteamBum bum,
    required Offset foot,
    required double dir,
    required double h,
    required double headR,
    required double strokeW,
    required Color ink,
    required Color outline,
    required Color coat,
    required ColorBitDepth bitDepth,
    required double alpha,
  }) {
    final beat = (bum.simAge * 2.4).floor() & 1;
    final act = bum.currentActivity;

    if (act == BumActivity.sleep) {
      final breathe = beat == 1 ? -h * 0.02 : 0.0;
      final hip = foot + Offset(-dir * h * 0.20, -h * 0.07);
      final neck = foot + Offset(dir * h * 0.16, -h * 0.12 + breathe);
      final headC = neck + Offset(dir * headR * 1.15, -headR * 0.20);
      final knee = hip + Offset(dir * h * 0.05, -h * 0.13);
      final ankle = foot + Offset(-dir * h * 0.28, -h * 0.02);
      final arm = neck + Offset(dir * h * 0.12, h * 0.07);

      void drawSleep(Paint p) {
        canvas.drawLine(hip, knee, p);
        canvas.drawLine(knee, ankle, p);
        canvas.drawLine(hip, neck, p);
        canvas.drawLine(neck, arm, p);
        canvas.drawCircle(headC, headR, p);
      }

      _drawOutlined(canvas, drawSleep, headC, headR, strokeW, ink, outline);
      _inkPaint
        ..color = coat
        ..strokeWidth = strokeW * 1.35;
      canvas.drawLine(
        Offset.lerp(hip, neck, 0.2)!,
        Offset.lerp(hip, neck, 0.85)! + Offset(0, -h * 0.04),
        _inkPaint,
      );
      final zPhase = (bum.simAge * 1.6).floor() % 3;
      final zTag = zPhase == 0 ? 'z' : (zPhase == 1 ? 'zZ' : 'zzZ');
      _paintAscii(
        canvas,
        zTag,
        Offset(headC.dx + dir * headR, headC.dy - headR * (2.0 + zPhase * 0.45)),
        color: quantizeColor(const Color(0xFF9AB4C2), bitDepth)
            .withValues(alpha: 0.85 * alpha),
        fontSize: math.max(7.0, h * 0.30),
        bitDepth: bitDepth,
      );
      return;
    }

    if (act == BumActivity.sit) {
      final hip = foot + Offset(-dir * h * 0.06, -h * 0.09);
      final neck = hip + Offset(dir * h * 0.08, -h * 0.32 + (beat * h * 0.02));
      final headC = neck + Offset(dir * h * 0.05, -headR * 1.05);
      final knee = hip + Offset(dir * h * 0.18, -h * 0.09);
      final ankle = foot + Offset(dir * h * 0.28, 0.0);
      final sh = Offset.lerp(hip, neck, 0.78)!;
      final hand = sh + Offset(dir * h * 0.24, h * 0.14 - beat * h * 0.03);

      void drawSit(Paint p) {
        canvas.drawLine(hip, knee, p);
        canvas.drawLine(knee, ankle, p);
        canvas.drawLine(hip, neck, p);
        canvas.drawCircle(headC, headR, p);
        canvas.drawLine(sh, hand, p);
      }

      _drawOutlined(canvas, drawSit, headC, headR, strokeW, ink, outline);
      _drawCoatAndBeanie(
        canvas,
        hip: hip,
        neck: neck,
        headC: headC,
        headR: headR,
        dir: dir,
        h: h,
        coat: coat,
        strokeW: strokeW,
      );
      if (beat == 0) {
        _paintAscii(
          canvas,
          '~',
          Offset(hand.dx + dir * headR, hand.dy - headR * 1.4),
          color: quantizeColor(const Color(0xFFC49752), bitDepth)
              .withValues(alpha: 0.75 * alpha),
          fontSize: math.max(7.0, h * 0.28),
          bitDepth: bitDepth,
        );
      }
      return;
    }

    final hip = foot + Offset(0.0, -h * 0.34);
    final neck = hip + Offset(dir * h * 0.15, -h * 0.33);
    final headC = neck + Offset(dir * h * 0.04, -headR * 1.1);
    final kneeF = hip + Offset(dir * h * 0.08, h * 0.17);
    final kneeB = hip + Offset(-dir * h * 0.07, h * 0.17);
    final sh = Offset.lerp(hip, neck, 0.80)!;
    final rub = beat == 1 ? -h * 0.03 : h * 0.02;
    final handA = sh + Offset(dir * h * 0.24, h * 0.06 + rub);
    final handB = sh + Offset(dir * h * 0.20, h * 0.10 - rub);

    void drawWarm(Paint p) {
      canvas.drawLine(hip, kneeF, p);
      canvas.drawLine(kneeF, foot + Offset(dir * h * 0.07, 0.0), p);
      canvas.drawLine(hip, kneeB, p);
      canvas.drawLine(kneeB, foot + Offset(-dir * h * 0.08, 0.0), p);
      canvas.drawLine(hip, neck, p);
      canvas.drawCircle(headC, headR, p);
      canvas.drawLine(sh, handA, p);
      canvas.drawLine(sh, handB, p);
    }

    _drawOutlined(canvas, drawWarm, headC, headR, strokeW, ink, outline);
    _drawCoatAndBeanie(
      canvas,
      hip: hip,
      neck: neck,
      headC: headC,
      headR: headR,
      dir: dir,
      h: h,
      coat: coat,
      strokeW: strokeW,
    );
    _paintAscii(
      canvas,
      beat == 0 ? '~' : '~~',
      Offset(handA.dx + dir * headR * 0.8, handA.dy - headR * 1.6),
      color: quantizeColor(const Color(0xFFC49752), bitDepth)
          .withValues(alpha: 0.78 * alpha),
      fontSize: math.max(7.0, h * 0.28),
      bitDepth: bitDepth,
    );
  }

  static void _drawOutlined(
    Canvas canvas,
    void Function(Paint p) drawFn,
    Offset headC,
    double headR,
    double strokeW,
    Color ink,
    Color outline,
  ) {
    _outlinePaint
      ..color = outline
      ..strokeWidth = strokeW + 1.6;
    drawFn(_outlinePaint);
    _fillPaint.color = outline;
    canvas.drawCircle(headC, headR, _fillPaint);
    _inkPaint
      ..color = ink
      ..strokeWidth = strokeW;
    drawFn(_inkPaint);
  }

  static void _drawCoatAndBeanie(
    Canvas canvas, {
    required Offset hip,
    required Offset neck,
    required Offset headC,
    required double headR,
    required double dir,
    required double h,
    required Color coat,
    required double strokeW,
    bool drawBindle = false,
  }) {
    _inkPaint
      ..color = coat
      ..strokeWidth = math.max(1.4, strokeW * 1.15);
    final sh = Offset.lerp(hip, neck, 0.72)!;
    final hem = hip + Offset(-dir * h * 0.14, h * 0.08);
    canvas.drawLine(sh, hem, _inkPaint);
    canvas.drawArc(
      Rect.fromCircle(center: headC, radius: headR * 1.05),
      math.pi,
      math.pi,
      false,
      _inkPaint,
    );
    if (drawBindle) {
      final stickEnd = sh + Offset(-dir * h * 0.24, -h * 0.14);
      canvas.drawLine(sh, stickEnd, _inkPaint);
      _fillPaint.color = coat;
      canvas.drawCircle(stickEnd, headR * 0.85, _fillPaint);
    }
  }

  static void _paintAscii(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    required double fontSize,
    required ColorBitDepth bitDepth,
  }) {
    final bucket = (fontSize * 2).round().clamp(10, 44);
    final aBucket = (color.a * 16).round().clamp(0, 16);
    final qCol = color.withValues(alpha: aBucket / 16.0);
    final key = '${text}_${bucket}_${qCol.toARGB32()}_${bitDepth.code}';
    if (_asciiCache.length > 128) _asciiCache.clear();
    final tp = _asciiCache.putIfAbsent(
      key,
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: qCol,
            fontSize: bucket / 2.0,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    tp.paint(canvas, center - Offset(tp.width * 0.5, tp.height * 0.5));
  }
}
