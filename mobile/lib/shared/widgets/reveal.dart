import 'package:material_ui/material_ui.dart';

import '../../core/theme/spacing.dart';

/// Fades its child in with a short rise. Give list items an increasing [index]
/// and they arrive one after another instead of all at once. With reduced
/// motion (the member's setting or the phone's) the child is simply there.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.rise = 14});
  final Widget child;

  /// Position in a staggered group: 0 starts at once.
  final int index;

  /// How far, in logical pixels, the child travels up while appearing.
  final double rise;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _t;
  bool _started = false;

  Duration get _delay => Motion.stagger * widget.index.clamp(0, 8);

  @override
  void initState() {
    super.initState();
    final total = Motion.slow + _delay;
    _c = AnimationController(vsync: this, duration: total);
    final start = _delay.inMilliseconds / total.inMilliseconds;
    _t = CurvedAnimation(parent: _c, curve: Interval(start, 1, curve: Motion.curve));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (_, child) => Opacity(
          opacity: _t.value,
          child: Transform.translate(offset: Offset(0, (1 - _t.value) * widget.rise), child: child),
        ),
      );
}
