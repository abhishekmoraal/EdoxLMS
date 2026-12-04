import 'package:flutter/material.dart';

/// True when the phone asks for less motion: animations then jump straight to the end.
bool _noMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// -- Fades and slides its child in, after [delay] (use increasing delays for a staggered entrance).
class XFadeSlideIn extends StatelessWidget {
  const XFadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 450),
    this.offset = 24,
  });

  final Widget child;
  final Duration delay, duration;

  /// Start this many pixels lower.
  final double offset;

  @override
  Widget build(BuildContext context) {
    if (_noMotion(context)) return child;
    final total = delay + duration;
    final start = total.inMilliseconds == 0 ? 0.0 : delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(offset: Offset(0, (1 - t) * offset), child: child),
      ),
    );
  }
}

/// -- A number that counts up from 0 to [value] (₹ amounts, counts ...). [format] turns the number into text.
class XCountUp extends StatelessWidget {
  const XCountUp({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration = const Duration(milliseconds: 900),
  });

  final double value;
  final String Function(double value) format;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (_noMotion(context)) return Text(format(value), style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v == value ? value : v), style: style),
    );
  }
}

/// -- A rounded progress bar that grows to [value] (0 to 1).
class XGrowingBar extends StatelessWidget {
  const XGrowingBar({super.key, required this.value, required this.color, this.height = 8, this.background});

  final double value;
  final Color color;
  final Color? background;
  final double height;

  @override
  Widget build(BuildContext context) {
    final target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    Widget bar(double v) => ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: v,
        minHeight: height,
        color: color,
        backgroundColor: background ?? color.withValues(alpha: 0.15),
      ),
    );
    if (_noMotion(context)) return bar(target);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => bar(v),
    );
  }
}
