import 'package:flutter/material.dart';
import 'package:paper_curl/paper_curl.dart' as curl;

/// Window of at most three prepared sheets. Package geometry and GPU shader
/// never own the reading bookmark or coverage; only user-completed turns emit.
class PageTurnView extends StatelessWidget {
  final Widget current;
  final Widget? previous, next;
  final bool reduced, spread;
  final Object pageKey;
  final Color paperColor;
  final void Function(int delta) onTurn;
  final VoidCallback? onTap;
  const PageTurnView({
    super.key,
    required this.current,
    this.previous,
    this.next,
    required this.reduced,
    required this.spread,
    required this.pageKey,
    required this.paperColor,
    required this.onTurn,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final initial = previous == null ? 0 : 1;
    final sheets = [
      if (previous != null) previous!,
      current,
      if (next != null) next!,
    ];
    if (reduced) {
      return _ReducedTurn(
        current: current,
        onTap: onTap,
        onTurn: (delta) {
          if ((delta > 0 && next != null) || (delta < 0 && previous != null)) {
            onTurn(delta);
          }
        },
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: curl.PageCurlView(
        key: ValueKey(pageKey),
        initialPage: initial,
        itemCount: sheets.length,
        itemBuilder: (_, index) => sheets[index],
        pageColor: paperColor,
        backColor: Color.alphaBlend(
          Colors.brown.withValues(alpha: 0.06),
          paperColor,
        ),
        shadow: 0.7,
        ink: 0.13,
        maxRadius: spread ? 70 : 48,
        onPageChanged: (index) {
          if (index != initial) onTurn(index - initial);
        },
      ),
    );
  }
}

class _ReducedTurn extends StatefulWidget {
  final Widget current;
  final VoidCallback? onTap;
  final void Function(int) onTurn;
  const _ReducedTurn({required this.current, this.onTap, required this.onTurn});
  @override
  State<_ReducedTurn> createState() => _ReducedTurnState();
}

class _ReducedTurnState extends State<_ReducedTurn> {
  double dx = 0;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onHorizontalDragStart: (_) => dx = 0,
    onHorizontalDragUpdate: (event) => dx += event.delta.dx,
    onHorizontalDragEnd: (event) {
      if (dx.abs() > 45) widget.onTurn(dx < 0 ? 1 : -1);
    },
    child: widget.current,
  );
}
