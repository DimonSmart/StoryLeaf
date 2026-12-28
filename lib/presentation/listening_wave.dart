import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

/// A tiny input-level indicator. Activity is audio level, not recognized words.
class ListeningWave extends StatefulWidget {
  final String label;
  final double Function() level;
  final bool reduced, dark;
  final VoidCallback onPause;
  const ListeningWave({
    super.key,
    required this.label,
    required this.level,
    required this.reduced,
    required this.dark,
    required this.onPause,
  });
  @override
  State<ListeningWave> createState() => _ListeningWaveState();
}

class _ListeningWaveState extends State<ListeningWave> {
  Timer? _timer;
  double _level = 0, _phase = 0;
  @override
  void initState() {
    super.initState();
    _level = widget.level().clamp(0, 1);
    _timer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      final input = widget.level().clamp(0, 1);
      final next = _level * .35 + input * .65;
      if ((next - _level).abs() < .01 && next < .02) {
        if (_level != 0) setState(() => _level = 0);
        return;
      }
      if (widget.reduced && (next - _level).abs() < .01) return;
      setState(() {
        _level = next;
        _phase += 1.25;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final forest = widget.dark
        ? const Color(0xffafc6a9)
        : const Color(0xff416b53);
    return Semantics(
      button: true,
      label: widget.label,
      child: Tooltip(
        message: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPause,
          child: SizedBox(
            width: 84,
            height: 44,
            child: Center(
              child: Container(
                height: 23,
                width: 84,
                decoration: BoxDecoration(
                  color: widget.dark
                      ? const Color(0xff41493c)
                      : const Color(0xffe9eddf),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: forest,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (int i = 0; i < 9; i++)
                      Container(
                        key: ValueKey('wave-bar-$i'),
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        width: 3,
                        height:
                            3 +
                            12 *
                                _level *
                                (.25 +
                                    .75 *
                                        (widget.reduced
                                            ? .55
                                            : (sin(_phase + i * .82) + 1) / 2)),
                        decoration: BoxDecoration(
                          color: forest,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
