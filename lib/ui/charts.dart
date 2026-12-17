import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/diagram_data.dart';
import 'theme.dart';

/// Pastel colors for chart parts, the same family as the map.
Color chartColor(int i) => HSLColor.fromAHSL(1, (i * 137.5 + 210) % 360, .55, .72).toColor();

/// One card per diagram: a caption and the chart that fits the spec. Every
/// chart draws itself in when it appears.
class DiagramCard extends StatelessWidget {
  const DiagramCard(this.spec, {super.key});

  final DiagramSpec spec;

  @override
  Widget build(BuildContext context) {
    final Widget chart = switch (spec) {
      DonutSpec s => DonutChart(s),
      BarsSpec s => BarsChart(s),
      LineSpec s => LineChart(s),
      HeatSpec s => Heatmap(s),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line, width: .8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(spec.title.toUpperCase(), style: AppText.mono(size: 10.5, ls: 1.1, color: AppColors.textFaint)),
          const SizedBox(height: 12),
          chart,
        ],
      ),
    );
  }
}

Widget _drawIn(Widget Function(double t) build) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 750),
      curve: Curves.easeOutCubic,
      builder: (_, t, __) => build(t),
    );

String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

void _text(Canvas c, String s, Offset at, {double size = 9.5, Color? color, bool center = false, bool right = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: AppText.mono(size: size, ls: 0, color: color ?? AppColors.textDim)),
    textDirection: TextDirection.ltr,
  )..layout();
  var x = at.dx;
  if (center) x -= tp.width / 2;
  if (right) x -= tp.width;
  tp.paint(c, Offset(x, at.dy));
}

// ----------------------------------------------------------------- donut

class DonutChart extends StatelessWidget {
  const DonutChart(this.spec, {super.key});
  final DonutSpec spec;

  @override
  Widget build(BuildContext context) {
    final total = spec.slices.fold<double>(0, (a, s) => a + s.value);
    return _drawIn(
      (t) => Row(
        children: [
          SizedBox(
            width: 128,
            height: 128,
            child: CustomPaint(painter: _DonutPainter(spec.slices, total, t)),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < math.min(spec.slices.length, 7); i++)
                  Opacity(
                    opacity: t,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Container(width: 9, height: 9, decoration: BoxDecoration(color: chartColor(i), shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(spec.slices[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                          Text(
                            '${_fmt(spec.slices[i].value)} · ${(100 * spec.slices[i].value / math.max(total, 1)).round()}%',
                            style: AppText.mono(size: 10.5),
                          ),
                        ],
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

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices, this.total, this.t);
  final List<Slice> slices;
  final double total, t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2 - 6;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..color = const Color(0x14FFFFFF);
    canvas.drawCircle(rect.center, r, base);
    if (total <= 0) return;
    var a = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final sweep = 2 * math.pi * slices[i].value / total * t;
      final gap = slices.length > 1 ? .04 : 0.0;
      canvas.drawArc(
        rect,
        a + gap / 2,
        math.max(0.0, sweep - gap),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.butt
          ..color = chartColor(i),
      );
      a += sweep;
    }
    _text(canvas, _fmt(total), rect.center - const Offset(0, 8), size: 16, color: AppColors.text, center: true);
  }

  @override
  bool shouldRepaint(_DonutPainter o) => o.t != t || o.total != total || o.slices != slices;
}

// ------------------------------------------------------------------ bars

class BarsChart extends StatelessWidget {
  const BarsChart(this.spec, {super.key});
  final BarsSpec spec;

  @override
  Widget build(BuildContext context) => _drawIn(
        (t) => SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _BarsPainter(spec, t))),
      );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.spec, this.t);
  final BarsSpec spec;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = spec.bars;
    if (bars.isEmpty) return;
    final maxV = math.max(1.0, bars.map((b) => b.value).reduce(math.max));
    const labelH = 16.0, topH = 14.0;
    final h = size.height - labelH - topH;
    final slot = size.width / bars.length;
    final w = math.min(26.0, slot * .62);
    canvas.drawLine(Offset(0, topH + h), Offset(size.width, topH + h), Paint()..color = AppColors.line..strokeWidth = .8);
    final step = bars.length > 8 ? 2 : 1;
    for (var i = 0; i < bars.length; i++) {
      final x = slot * i + (slot - w) / 2;
      final bh = h * bars[i].value / maxV * t;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, topH + h - bh, w, bh), const Radius.circular(5));
      canvas.drawRRect(r, Paint()..color = chartColor(0).withAlpha(bars[i].value == 0 ? 40 : 230));
      if (bars[i].value > 0 && t > .6) {
        _text(canvas, _fmt(bars[i].value), Offset(x + w / 2, topH + h - bh - 13), center: true, size: 9);
      }
      if (i % step == (bars.length - 1) % step) {
        _text(canvas, bars[i].label, Offset(x + w / 2, topH + h + 3), center: true, size: 8.5, color: AppColors.textFaint);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter o) => o.t != t || o.spec != spec;
}

// ------------------------------------------------------------------ line

class LineChart extends StatelessWidget {
  const LineChart(this.spec, {super.key});
  final LineSpec spec;

  @override
  Widget build(BuildContext context) => _drawIn(
        (t) => SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _LinePainter(spec, t))),
      );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.spec, this.t);
  final LineSpec spec;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = spec.points;
    if (pts.length < 2) return;
    final t0 = pts.first.at.millisecondsSinceEpoch.toDouble();
    final span = math.max(1.0, pts.last.at.millisecondsSinceEpoch - t0);
    var lo = pts.map((p) => p.value).reduce(math.min), hi = pts.map((p) => p.value).reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final pad = (hi - lo) * .12;
    lo -= pad;
    hi += pad;
    const left = 4.0, bottom = 18.0, top = 8.0;
    final w = size.width - left - 4, h = size.height - bottom - top;
    Offset at(SeriesPoint p) => Offset(
          left + w * (p.at.millisecondsSinceEpoch - t0) / span,
          top + h * (1 - (p.value - lo) / (hi - lo)),
        );
    for (var i = 0; i < 3; i++) {
      final y = top + h * i / 2;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), Paint()..color = const Color(0x14FFFFFF)..strokeWidth = .8);
    }
    final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
    for (final p in pts.skip(1)) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    final clip = Rect.fromLTWH(0, 0, left + w * t + 6, size.height);
    canvas.save();
    canvas.clipRect(clip);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = chartColor(0),
    );
    for (final p in pts) {
      canvas.drawCircle(at(p), 3, Paint()..color = chartColor(0));
    }
    canvas.restore();
    String d(DateTime x) => '${x.day}.${x.month.toString().padLeft(2, '0')}';
    _text(canvas, d(pts.first.at), Offset(left, size.height - 13), size: 8.5, color: AppColors.textFaint);
    _text(canvas, d(pts.last.at), Offset(size.width - 4, size.height - 13), size: 8.5, color: AppColors.textFaint, right: true);
    final unit = spec.unit.isEmpty ? '' : ' ${spec.unit}';
    _text(canvas, '${_fmt(pts.last.value)}$unit', at(pts.last) + const Offset(-4, -16), color: AppColors.text, right: true);
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.t != t || o.spec != spec;
}

// --------------------------------------------------------------- heatmap

class Heatmap extends StatelessWidget {
  const Heatmap(this.spec, {super.key});
  final HeatSpec spec;

  @override
  Widget build(BuildContext context) => _drawIn(
        (t) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 7 * 15.0, width: double.infinity, child: CustomPaint(painter: _HeatPainter(spec, t))),
            if (spec.caption.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(spec.caption, style: AppText.mono(size: 11, color: AppColors.text)),
            ],
          ],
        ),
      );
}

class _HeatPainter extends CustomPainter {
  _HeatPainter(this.spec, this.t);
  final HeatSpec spec;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final first = DateTime(spec.from.year, spec.from.month, spec.from.day - (spec.from.weekday - 1));
    final weeks = (spec.to.difference(first).inDays ~/ 7) + 1;
    final cell = math.min(15.0, size.width / weeks);
    final maxV = math.max(1, spec.days.values.fold<int>(0, math.max));
    for (var w = 0; w < weeks; w++) {
      final appear = ((t * (weeks + 6) - w) / 6).clamp(0.0, 1.0);
      for (var d = 0; d < 7; d++) {
        final day = DateTime(first.year, first.month, first.day + w * 7 + d);
        if (day.isBefore(spec.from) || day.isAfter(spec.to)) continue;
        final v = spec.days[day] ?? 0;
        final color = v == 0
            ? const Color(0x14FFFFFF)
            : chartColor(0).withAlpha((90 + 165 * v / maxV).round());
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * cell + 1, d * cell + 1, (cell - 2) * appear, (cell - 2) * appear), const Radius.circular(3)),
          Paint()..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter o) => o.t != t || o.spec != spec;
}
