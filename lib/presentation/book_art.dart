import 'package:flutter/material.dart';

import '../domain/book.dart';

const cream = Color(0xfffaf4e7);
const forest = Color(0xff416b53);
const ink = Color(0xff29251f);

class BookCover extends StatelessWidget {
  final BookEdition book;
  const BookCover(this.book, {super.key});
  @override
  Widget build(BuildContext context) {
    final russian = book.language == BookLanguage.ru;
    if (!russian) return _TomCover(book);
    return AspectRatio(
      aspectRatio: .71,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: russian ? const Color(0xff7f402c) : const Color(0xff244c49),
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(4),
            right: Radius.circular(10),
          ),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              offset: Offset(3, 8),
              blurRadius: 13,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(4),
            right: Radius.circular(10),
          ),
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: 200,
              height: 280,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: StoryArt(russian)),
                  Positioned(
                    left: 7,
                    top: 0,
                    bottom: 0,
                    width: 4,
                    child: ColoredBox(color: Colors.black26),
                  ),
                  Positioned(
                    top: 14,
                    left: 16,
                    right: 13,
                    child: Column(
                      children: [
                        Text(
                          russian ? 'КЛАССИКА' : 'CLASSIC LIBRARY',
                          style: const TextStyle(
                            color: Color(0xfff0d7a1),
                            fontSize: 8,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            russian ? 'Филипок' : 'TOM',
                            style: const TextStyle(
                              fontFamily: 'StorySerif',
                              fontWeight: FontWeight.w700,
                              fontSize: 32,
                              color: cream,
                            ),
                          ),
                        ),
                        if (!russian)
                          const FittedBox(
                            child: Text(
                              'SAWYER',
                              style: TextStyle(
                                fontFamily: 'StorySerif',
                                fontWeight: FontWeight.bold,
                                fontSize: 30,
                                color: cream,
                              ),
                            ),
                          ),
                        Text(
                          book.author,
                          style: const TextStyle(
                            color: Color(0xffefd7a7),
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  const Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Center(
                      child: Text(
                        'S T O R Y L E A F',
                        style: TextStyle(color: Color(0xffe6d0a6), fontSize: 9),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Original generated illustration, chosen in the editable Hosted design. Title
/// is vector text above the image, so it remains legible at thumbnail sizes.
class _TomCover extends StatelessWidget {
  final BookEdition book;
  const _TomCover(this.book);
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: .71,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            offset: Offset(3, 8),
            blurRadius: 13,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: 200,
            height: 280,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/art/tom-sawyer.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 78,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0xfffce58c).withValues(alpha: .25),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 13,
                  right: 13,
                  top: 9,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'TOM SAWYER',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'StorySerif',
                          fontSize: 25,
                          height: .98,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xff214b43),
                          shadows: [
                            Shadow(
                              color: const Color(0xfff9e089),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        book.author,
                        style: const TextStyle(
                          fontFamily: 'StorySerif',
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: Color(0xff214b43),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  width: 5,
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(color: Colors.black26),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 7,
                  child: Text(
                    'S T O R Y L E A F',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Original vector illustration: a Mississippi dusk / a village school.
class StoryArt extends CustomPainter {
  final bool russian;
  const StoryArt(this.russian);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 280);
    void path(List<Offset> pts, Color color) {
      final p = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        p.lineTo(o.dx, o.dy);
      }
      p.close();
      canvas.drawPath(p, Paint()..color = color);
    }

    final p = Paint()..color = const Color(0xffe8c782).withValues(alpha: .85);
    canvas.drawCircle(Offset(russian ? 150 : 143, 155), 29, p);
    path([
      const Offset(0, 200),
      const Offset(44, 145),
      const Offset(83, 188),
      const Offset(130, 150),
      const Offset(200, 192),
      const Offset(200, 280),
      const Offset(0, 280),
    ], russian ? const Color(0xffb98a59) : const Color(0xff71917a));
    path([
      const Offset(0, 206),
      const Offset(42, 183),
      const Offset(91, 214),
      const Offset(170, 185),
      const Offset(200, 219),
      const Offset(200, 280),
      const Offset(0, 280),
    ], russian ? const Color(0xff805a41) : const Color(0xff3d6c61));
    if (russian) {
      canvas.drawRect(
        const Rect.fromLTWH(70, 174, 66, 46),
        Paint()..color = const Color(0xffe4bd7b),
      );
      path([
        const Offset(62, 175),
        const Offset(103, 140),
        const Offset(146, 175),
      ], const Color(0xff412e2b));
      canvas.drawRect(
        const Rect.fromLTWH(96, 192, 15, 28),
        Paint()..color = const Color(0xff8a5638),
      );
      for (final x in [80.0, 117.0]) {
        canvas.drawRect(
          Rect.fromLTWH(x, 186, 10, 12),
          Paint()..color = const Color(0xfff9ead2),
        );
      }
      canvas.drawCircle(
        const Offset(46, 215),
        8,
        Paint()..color = const Color(0xffeac59c),
      );
      path([
        const Offset(37, 210),
        const Offset(46, 199),
        const Offset(55, 210),
      ], const Color(0xff4b332c));
      path([
        const Offset(40, 224),
        const Offset(52, 224),
        const Offset(57, 254),
        const Offset(35, 254),
      ], const Color(0xffbf9256));
    } else {
      path([
        const Offset(0, 233),
        const Offset(73, 217),
        const Offset(200, 230),
        const Offset(200, 280),
        const Offset(0, 280),
      ], const Color(0xff37636a));
      for (var i = 0; i < 7; i++) {
        canvas.drawLine(
          Offset(12 + i * 25, 235 + i % 3 * 9),
          Offset(42 + i * 25, 235 + i % 3 * 9),
          Paint()
            ..color = const Color(0xffc7c394).withValues(alpha: .5)
            ..strokeWidth = 1,
        );
      }
      path([
        const Offset(61, 232),
        const Offset(146, 232),
        const Offset(132, 244),
        const Offset(78, 244),
      ], const Color(0xffb6905c));
      canvas.drawLine(
        const Offset(105, 231),
        const Offset(105, 181),
        Paint()
          ..color = const Color(0xff4d392f)
          ..strokeWidth = 2,
      );
      path([
        const Offset(108, 186),
        const Offset(108, 226),
        const Offset(145, 226),
      ], const Color(0xfff0d8a2));
      path([
        const Offset(102, 193),
        const Offset(102, 226),
        const Offset(79, 226),
      ], const Color(0xffd0b67c));
    }
    for (final x in [7.0, 184.0]) {
      canvas.drawRect(
        Rect.fromLTWH(x, 166, 5, 80),
        Paint()..color = const Color(0xff3e382e),
      );
      for (var i = 0; i < 3; i++) {
        path([
          Offset(x - 19, 201 - i * 16),
          Offset(x + 2, 155 - i * 12),
          Offset(x + 23, 201 - i * 16),
        ], const Color(0xff283e37));
      }
    }
    canvas.drawRect(
      const Rect.fromLTWH(12, 9, 180, 261),
      Paint()
        ..color = const Color(0xffe2c893).withValues(alpha: .50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(StoryArt oldDelegate) => oldDelegate.russian != russian;
}
