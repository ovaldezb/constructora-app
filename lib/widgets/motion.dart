import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Curva "de plano": arranca decidida y asienta suave (la misma de la web).
const Curve archCurve = Cubic(0.22, 1, 0.36, 1);

/// ¿El usuario pidió menos movimiento en el sistema?
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Aparece subiendo y desvaneciéndose. [delay] escalona listas sin usar timers
/// (el retraso va dentro de la curva, así las pruebas con pumpAndSettle terminan).
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 520),
    this.offset = const Offset(0, 0.08),
    this.scale = 1,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;

  /// Desplazamiento inicial, en fracción del tamaño del hijo.
  final Offset offset;

  /// Escala inicial (1 = sin zoom).
  final double scale;

  /// Retraso para el elemento [index] de una lista (máximo ~0.5 s).
  static Duration stagger(int index, {int stepMs = 60}) =>
      Duration(milliseconds: (index * stepMs).clamp(0, 480));

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.delay + widget.duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(
      widget.delay.inMicroseconds /
          (widget.delay + widget.duration).inMicroseconds,
      1,
      curve: archCurve,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.status == AnimationStatus.dismissed) {
      if (reduceMotion(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final v = _t.value;
        return Opacity(
          opacity: v.clamp(0, 1),
          child: FractionalTranslation(
            translation: Offset.lerp(widget.offset, Offset.zero, v)!,
            child: widget.scale == 1
                ? child
                : Transform.scale(
                    scale: widget.scale + (1 - widget.scale) * v,
                    child: child,
                  ),
          ),
        );
      },
    );
  }
}

/// Se hunde un poco al presionarlo: respuesta táctil sin cambiar el comportamiento del hijo.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.scale = 0.96,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (widget.enabled && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : archCurve,
        child: widget.child,
      ),
    );
  }
}

/// Número que cuenta desde 0 hasta [value] la primera vez y entre valores después.
class CountUpText extends StatelessWidget {
  const CountUpText(this.value, {super.key, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return Text('$value', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: archCurve,
      builder: (context, v, _) => Text('${v.round()}', style: style),
    );
  }
}

/// Retícula de plano (líneas finas cada [cell] y gruesas cada 4).
class BlueprintPainter extends CustomPainter {
  const BlueprintPainter({
    this.color = Colors.white,
    this.opacity = 0.06,
    this.cell = 24,
  });

  final Color color;
  final double opacity;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final minor = Paint()
      ..color = color.withValues(alpha: opacity)
      ..strokeWidth = 0.6;
    final major = Paint()
      ..color = color.withValues(alpha: opacity * 1.7)
      ..strokeWidth = 0.8;
    var i = 0;
    for (double x = 0; x <= size.width; x += cell, i++) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % 4 == 0 ? major : minor,
      );
    }
    i = 0;
    for (double y = 0; y <= size.height; y += cell, i++) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        i % 4 == 0 ? major : minor,
      );
    }
  }

  @override
  bool shouldRepaint(BlueprintPainter old) =>
      old.color != color || old.opacity != opacity || old.cell != cell;
}

/// Fondo azul de la marca con retícula de plano y un brillo dorado tenue.
class BlueprintBackground extends StatelessWidget {
  const BlueprintBackground({
    super.key,
    this.child,
    this.gradient = AppColors.splashGradient,
  });

  final Widget? child;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gradient),
      child: CustomPaint(
        painter: const BlueprintPainter(),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.8, -0.9),
              radius: 1.1,
              colors: [
                AppColors.accentLight.withValues(alpha: 0.10),
                Colors.transparent,
              ],
            ),
          ),
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Barra dorada que se "dibuja" de izquierda a derecha.
class GoldRule extends StatelessWidget {
  const GoldRule({super.key, this.width = 50, this.delay = Duration.zero});

  final double width;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final bar = Container(
      width: width,
      height: 3,
      decoration: BoxDecoration(
        gradient: AppColors.accentGradient,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    if (reduceMotion(context)) return bar;
    final total = delay + const Duration(milliseconds: 700);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: archCurve,
      ),
      builder: (context, v, child) => Align(
        alignment: Alignment.center,
        widthFactor: 1,
        child: ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: v,
            child: child,
          ),
        ),
      ),
      child: bar,
    );
  }
}

/// Encabezado de AppBar con degradado y retícula de plano.
class BlueprintAppBarBackground extends StatelessWidget {
  const BlueprintAppBarBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.primaryGradient),
        ),
        const CustomPaint(painter: BlueprintPainter(opacity: 0.05, cell: 18)),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  AppColors.accent.withValues(alpha: 0.7),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
