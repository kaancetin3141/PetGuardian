import 'package:flutter/material.dart';

import 'pet_health.dart';

/// Line chart of the weight over time, spaced by real dates.
class WeightChart extends StatelessWidget {
  const WeightChart({super.key, required this.weights});

  /// Oldest first, at least two entries.
  final List<WeightEntry> weights;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Kilo grafiği, ${formatWeight(weights.first.kg)} ile '
          '${formatWeight(weights.last.kg)} arası',
      child: SizedBox(
        height: 140,
        width: double.infinity,
        child: CustomPaint(
          painter: _WeightPainter(
            weights: weights,
            line: scheme.primary,
            grid: scheme.outlineVariant,
            text: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _WeightPainter extends CustomPainter {
  _WeightPainter({
    required this.weights,
    required this.line,
    required this.grid,
    required this.text,
  });

  final List<WeightEntry> weights;
  final Color line;
  final Color grid;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    var low = weights.first.kg;
    var high = low;
    for (final entry in weights) {
      if (entry.kg < low) low = entry.kg;
      if (entry.kg > high) high = entry.kg;
    }

    const labelWidth = 58.0;
    const pad = 10.0;
    final plot = Rect.fromLTRB(
      labelWidth,
      pad,
      size.width - pad,
      size.height - pad,
    );
    final span = high - low;
    double y(double kg) =>
        span == 0 ? plot.center.dy : plot.bottom - (kg - low) / span * plot.height;

    void label(double kg) {
      final painter = TextPainter(
        text: TextSpan(
          text: formatWeight(kg),
          style: TextStyle(color: text, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: labelWidth - 6);
      painter.paint(canvas, Offset(0, y(kg) - painter.height / 2));
      canvas.drawLine(
        Offset(plot.left, y(kg)),
        Offset(plot.right, y(kg)),
        Paint()..color = grid,
      );
      painter.dispose();
    }

    label(high);
    if (span != 0) label(low);

    final first = weights.first.date;
    final days = daysBetween(first, weights.last.date);
    final points = [
      for (final entry in weights)
        Offset(
          days == 0
              ? plot.center.dx
              : plot.left +
                  daysBetween(first, entry.date) / days * plot.width,
          y(entry.kg),
        ),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    for (final point in points) {
      canvas.drawCircle(point, 4, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_WeightPainter old) =>
      old.weights != weights || old.line != line || old.text != text;
}
