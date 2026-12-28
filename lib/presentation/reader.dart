import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';
import '../application/app_model.dart';
import 'book_art.dart';
import 'paginator.dart';
import 'page_turn.dart';

class ReaderScreen extends StatefulWidget {
  final StoryModel model;
  final BookEdition book;
  final int? startWord;
  const ReaderScreen(this.model, this.book, {super.key, this.startWord});
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  late int anchor =
      widget.startWord ?? widget.model.bookmarks[widget.book.id] ?? 0;
  bool controls = true, notifying = false;
  String? layoutKey;
  Future<PageLayout>? pendingLayout;
  late StoryModel m = widget.model;
  BookEdition get b => widget.book;
  late final Future<EngineAvailability> engineAvailability = _availability();
  Future<EngineAvailability> _availability() async {
    final speech = await m.recognizer.checkAvailability(b.language);
    return speech.ready ? m.aligner.checkAvailability(b.language) : speech;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    m.addListener(changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    m.removeListener(changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      m.stopReading();
    }
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    final p = m.planFor(b);
    if (p?.status == PlanStatus.completed &&
        p?.acknowledged == false &&
        !notifying) {
      notifying = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await m.acknowledge(p!);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              m.t(
                'Today’s goal is complete! Rest or read on.',
                'План на сегодня выполнен! Можно отдохнуть или читать дальше.',
              ),
            ),
            action: SnackBarAction(
              label: m.t('Read on', 'Читать дальше'),
              onPressed: () {},
            ),
          ),
        );
      });
    }
  }

  Future<void> go(PageLayout layout, int page, bool spread) async {
    final index = page.clamp(0, layout.pages.length - 1);
    setState(() => anchor = layout.pages[index].start);
    final stop = spread && index + 1 < layout.pages.length
        ? layout.pages[index + 1].end
        : layout.pages[index].end;
    m.session?.setVisibleRange(WordRange(anchor, stop));
    await m.bookmark(b, anchor);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark
        ? const Color(0xff302e28)
        : m.palette == 'white'
        ? const Color(0xfffdfcf8)
        : cream;
    final plan = m.planFor(b), coverage = m.coverage(b, day: m.today);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          m.stopReading();
          m.bookmark(b, anchor);
        }
      },
      child: Scaffold(
        backgroundColor: dark
            ? const Color(0xff201f1b)
            : const Color(0xffdde5d9),
        appBar: AppBar(
          backgroundColor: paper,
          title: Opacity(
            opacity: controls ? 1 : 0,
            child: Text(
              b.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'StorySerif', fontSize: 18),
            ),
          ),
          actions: [
            if (controls)
              IconButton(
                tooltip: m.t('Text size', 'Размер текста'),
                icon: const Icon(Icons.text_fields),
                onPressed: () => showModalBottomSheet(
                  context: context,
                  builder: (_) => TextSettings(m),
                ),
              ),
            if (controls)
              IconButton(
                tooltip: m.t('Chapters', 'Оглавление'),
                icon: const Icon(Icons.list),
                onPressed: () => showModalBottomSheet(
                  context: context,
                  builder: (ctx) => ListView(
                    children: [
                      for (final c in b.chapters)
                        ListTile(
                          title: Text(c.title),
                          onTap: () {
                            setState(() => anchor = c.range.start);
                            m.bookmark(b, anchor);
                            Navigator.pop(ctx);
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (m.demo)
                Container(
                  color: const Color(0xfff0d7a1),
                  width: double.infinity,
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    m.t('DEMO · Synthetic data', 'ДЕМО · Данные симулированы'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final spread =
                          box.maxWidth >= 760 &&
                          box.maxWidth > box.maxHeight * 1.1;
                      final margin = spread
                          ? 36.0
                          : box.maxWidth < 500
                          ? 22.0
                          : ((box.maxWidth - 620) / 2).clamp(40.0, 170.0);
                      final width =
                          (spread ? box.maxWidth / 2 : box.maxWidth) -
                          margin * 2;
                      final height = (box.maxHeight - 145).clamp(90.0, 2000.0);
                      final scale = MediaQuery.textScalerOf(context).scale(1);
                      final spec = LayoutSpec(width, height, m.fontSize, scale);
                      final key =
                          '${spec.width.round()}:${spec.height.round()}:${spec.fontSize}:${spec.scale}:$spread';
                      if (key != layoutKey) {
                        layoutKey = key;
                        pendingLayout = const TextPaginator().layout(b, spec);
                      }
                      return FutureBuilder<PageLayout>(
                        future: pendingLayout,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Center(
                              child: Text(
                                m.t(
                                  'Could not lay out the book',
                                  'Не удалось разметить книгу',
                                ),
                              ),
                            );
                          }
                          if (snapshot.connectionState !=
                                  ConnectionState.done ||
                              !snapshot.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          final layout = snapshot.data!, step = spread ? 2 : 1;
                          m.readerLayouts[b.id] = layout;
                          var page = layout.pageFor(anchor);
                          if (spread) page = (page ~/ 2) * 2;
                          final currentPage = page;
                          Widget pages(int index) => Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _paperPage(
                                  layout,
                                  index,
                                  margin,
                                  paper,
                                  spread,
                                  false,
                                ),
                              ),
                              if (spread)
                                Expanded(
                                  child: _paperPage(
                                    layout,
                                    index + 1,
                                    margin,
                                    paper,
                                    spread,
                                    true,
                                  ),
                                ),
                            ],
                          );
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  offset: Offset(0, 5),
                                  blurRadius: 18,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: PageTurnView(
                                      current: pages(page),
                                      pageKey: "$key:$page",
                                      paperColor: paper,
                                      previous: page > 0
                                          ? pages(
                                              (page - step).clamp(
                                                0,
                                                layout.pages.length - 1,
                                              ),
                                            )
                                          : null,
                                      next: page + step < layout.pages.length
                                          ? pages(page + step)
                                          : null,
                                      spread: spread,
                                      reduced:
                                          m.reduceMotion ||
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          ),
                                      onTurn: (dir) => go(
                                        layout,
                                        currentPage + dir * step,
                                        spread,
                                      ),
                                      onTap: () =>
                                          setState(() => controls = !controls),
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: dark
                                                ? const Color(0xff3d4b37)
                                                : const Color(0xff243f31),
                                            width: 2.5,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (controls)
                                    Positioned(
                                      left: 1,
                                      bottom: 3,
                                      child: IconButton.filledTonal(
                                        tooltip: m.t(
                                          'Previous page',
                                          'Предыдущая страница',
                                        ),
                                        onPressed: page > 0
                                            ? () => go(
                                                layout,
                                                page - step,
                                                spread,
                                              )
                                            : null,
                                        icon: const Icon(Icons.chevron_left),
                                      ),
                                    ),
                                  if (controls)
                                    Positioned(
                                      right: 1,
                                      bottom: 3,
                                      child: IconButton.filledTonal(
                                        tooltip: m.t(
                                          'Next page',
                                          'Следующая страница',
                                        ),
                                        onPressed:
                                            page + step < layout.pages.length
                                            ? () => go(
                                                layout,
                                                page + step,
                                                spread,
                                              )
                                            : null,
                                        icon: const Icon(Icons.chevron_right),
                                      ),
                                    ),
                                  if (m.demo && controls)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: PopupMenuButton<String>(
                                        tooltip: m.t(
                                          'Synthetic scenario',
                                          'Демо-сценарий',
                                        ),
                                        icon: const Icon(
                                          Icons.science_outlined,
                                        ),
                                        onSelected: (value) => m.playDemo(
                                          b,
                                          value,
                                          WordRange(
                                            layout.pages[page].start,
                                            layout
                                                .pages[(page + step - 1).clamp(
                                                  0,
                                                  layout.pages.length - 1,
                                                )]
                                                .end,
                                          ),
                                        ),
                                        itemBuilder: (_) => [
                                          for (final item in [
                                            (
                                              'normal',
                                              m.t(
                                                'Read next words',
                                                'Следующие слова',
                                              ),
                                            ),
                                            ('120', '120'),
                                            ('100', '100'),
                                            ('80', '80'),
                                            (
                                              'extra',
                                              m.t(
                                                '150 beyond goal',
                                                '150 сверх цели',
                                              ),
                                            ),
                                            (
                                              'duplicate',
                                              m.t(
                                                'Duplicate final',
                                                'Повтор final',
                                              ),
                                            ),
                                            (
                                              'skip',
                                              m.t('Skip word', 'Пропуск слова'),
                                            ),
                                            (
                                              'repeat',
                                              m.t('Read again', 'Перечитать'),
                                            ),
                                            (
                                              'error',
                                              m.t(
                                                'A reading error',
                                                'Ошибка чтения',
                                              ),
                                            ),
                                            (
                                              'mismatch',
                                              m.t(
                                                'Other voice',
                                                'Другой голос',
                                              ),
                                            ),
                                            (
                                              'pending',
                                              m.t(
                                                'Pending voice',
                                                'Ожидание голоса',
                                              ),
                                            ),
                                          ])
                                            PopupMenuItem(
                                              value: item.$1,
                                              child: Text(item.$2),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
              ColoredBox(
                color: paper,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (plan != null)
                        Row(
                          children: [
                            const Icon(Icons.eco_outlined, color: forest),
                            const SizedBox(width: 8),
                            Expanded(
                              child: LinearProgressIndicator(
                                value: goalPercent(plan, coverage) / 100,
                                minHeight: 7,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              plan.status == PlanStatus.completed
                                  ? m.t('Complete', 'Выполнено')
                                  : !m.hasData(b, day: m.today)
                                  ? m.t('Tracking unavailable', 'Нет измерений')
                                  : '${coverage.words.where(plan.range.contains).length} / ${plan.range.length} · ${goalPercent(plan, coverage)}%',
                            ),
                          ],
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (m.demo)
                            TextButton.icon(
                              onPressed: m.session?.active == true
                                  ? m.stopReading
                                  : () => m.startReading(
                                      b,
                                      WordRange(
                                        anchor,
                                        (anchor + 40).clamp(0, b.words.length),
                                      ),
                                    ),
                              icon: Icon(
                                m.session?.active == true
                                    ? Icons.pause_circle_outline
                                    : Icons.play_circle_outline,
                              ),
                              label: Text(
                                m.session?.active == true
                                    ? m.t('Pause', 'Пауза')
                                    : m.t('Start demo', 'Начать демо'),
                              ),
                            )
                          else
                            Expanded(
                              child: FutureBuilder<EngineAvailability>(
                                future: engineAvailability,
                                builder: (context, snapshot) {
                                  if (snapshot.data?.ready == true) {
                                    return TextButton.icon(
                                      onPressed: m.session?.active == true
                                          ? m.stopReading
                                          : () => m.startReading(
                                              b,
                                              WordRange(
                                                anchor,
                                                (anchor + 40).clamp(
                                                  0,
                                                  b.words.length,
                                                ),
                                              ),
                                            ),
                                      icon: Icon(
                                        m.session?.active == true
                                            ? Icons.pause_circle_outline
                                            : Icons.mic_none,
                                      ),
                                      label: Text(
                                        m.session?.active == true
                                            ? m.t('Pause', 'Пауза')
                                            : m.t(
                                                'Start reading aloud',
                                                'Начать чтение вслух',
                                              ),
                                      ),
                                    );
                                  }
                                  return Text(
                                    m.t(
                                      'Read freely · Recognition currently unavailable',
                                      'Свободное чтение · Распознавание пока недоступно',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12),
                                  );
                                },
                              ),
                            ),
                          if (m.session?.error != null)
                            const Icon(Icons.info_outline),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _paperPage(
    PageLayout layout,
    int index,
    double margin,
    Color paper,
    bool spread,
    bool right,
  ) {
    if (index >= layout.pages.length) return ColoredBox(color: paper);
    final range = layout.pages[index],
        c = b.chapters[b.words[range.start].chapter];
    final first = range.start == c.range.start;
    final confirmed = m.coverage(b).words,
        provisional = m.session?.book.id == b.id
            ? m.session!.provisional
            : <int>{};
    final color = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xfff1e7cf)
        : ink;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentWord = m.session?.book.id == b.id ? m.session!.position : null;
    final readStyle = TextStyle(
      backgroundColor: isDark
          ? const Color(0xff405d45)
          : const Color(0xffd5e8d2),
    );
    final currentStyle = TextStyle(
      backgroundColor: isDark
          ? const Color(0xff638569)
          : const Color(0xff9cc9a5),
      decoration: TextDecoration.underline,
      decorationColor: isDark ? const Color(0xffc7e7c9) : forest,
      decorationThickness: 2,
    );
    final partialStyle = TextStyle(
      backgroundColor: isDark
          ? const Color(0xff806c3b)
          : const Color(0xfff3dda1),
      decoration: TextDecoration.underline,
    );

    return Container(
      decoration: BoxDecoration(
        color: paper,
        gradient: spread
            ? LinearGradient(
                begin: right ? Alignment.centerLeft : Alignment.centerRight,
                end: right ? Alignment.centerRight : Alignment.centerLeft,
                colors: [
                  Color.alphaBlend(Colors.black.withValues(alpha: .13), paper),
                  paper,
                  paper,
                ],
                stops: const [0, .08, 1],
              )
            : null,
      ),
      padding: EdgeInsets.symmetric(horizontal: margin, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: first ? 86 : 48,
            child: first
                ? Row(
                    children: [
                      SizedBox(
                        width: 72,
                        height: 78,
                        child: b.language == BookLanguage.en
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: Image.asset(
                                  'assets/art/tom-sawyer.png',
                                  fit: BoxFit.cover,
                                  alignment: Alignment.bottomCenter,
                                ),
                              )
                            : const CustomPaint(painter: StoryArt(true)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          c.title,
                          style: TextStyle(
                            fontFamily: 'StorySerif',
                            color: color,
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: Text(
                      c.title.toUpperCase(),
                      style: TextStyle(
                        color: color.withValues(alpha: .55),
                        fontSize: 10,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: Text.rich(
                TextSpan(
                  style: TextStyle(
                    inherit: false,
                    fontFamily: 'StorySerif',
                    height: 1.55,
                    fontSize: m.fontSize,
                    color: color,
                  ),
                  children: [
                    for (var i = range.start; i < range.end; i++) ...[
                      TextSpan(
                        text: b.words[i].text,
                        style: confirmed.contains(i)
                            ? (currentWord == i ? currentStyle : readStyle)
                            : provisional.contains(i)
                            ? partialStyle
                            : null,
                      ),
                      TextSpan(
                        text: i == range.end - 1
                            ? b.suffix(i).trimRight()
                            : b.suffix(i),
                        // Join adjacent accepted spans into a continuous fill,
                        // but preserve a visible gap at unconfirmed words.
                        style:
                            confirmed.contains(i) && confirmed.contains(i + 1)
                            ? readStyle
                            : null,
                      ),
                    ],
                  ],
                ),
                softWrap: true,
              ),
            ),
          ),
          SizedBox(
            height: 22,
            child: Center(
              child: Text(
                '${index + 1}  /  ${layout.pages.length}',
                style: TextStyle(
                  fontSize: 11,
                  color: color.withValues(alpha: .6),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TextSettings extends StatelessWidget {
  final StoryModel m;
  const TextSettings(this.m, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (_, _) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              m.t('Reading comfort', 'Удобство чтения'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Slider(
              value: m.fontSize,
              min: 16,
              max: 34,
              divisions: 9,
              label: m.fontSize.round().toString(),
              onChanged: (v) => m.settings(font: v),
            ),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'white',
                  label: Text(m.t('Light', 'Светлая')),
                ),
                ButtonSegment(
                  value: 'paper',
                  label: Text(m.t('Paper', 'Бумага')),
                ),
                ButtonSegment(
                  value: 'dark',
                  label: Text(m.t('Dark', 'Тёмная')),
                ),
              ],
              selected: {m.palette},
              onSelectionChanged: (v) => m.settings(palette: v.first),
            ),
            SwitchListTile(
              value: m.reduceMotion,
              onChanged: (v) => m.settings(reduced: v),
              title: Text(m.t('Reduce motion', 'Уменьшить движение')),
            ),
          ],
        ),
      ),
    ),
  );
}
