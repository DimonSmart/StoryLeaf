import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';

import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';
import '../application/app_model.dart';
import 'book_art.dart';
import 'paginator.dart';
import 'page_turn.dart';
import 'listening_wave.dart';

class ReaderScreen extends StatefulWidget {
  final StoryModel model;
  final BookEdition book;
  final int? startWord;
  final bool readAloud;
  const ReaderScreen(
    this.model,
    this.book, {
    super.key,
    this.startWord,
    this.readAloud = false,
  });
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  late int anchor =
      widget.startWord ?? widget.model.bookmarks[widget.book.id] ?? 0;
  bool controls = false, notifying = false;
  late bool _autoStartPending = widget.readAloud;
  String? layoutKey;
  Future<PageLayout>? pendingLayout;
  late StoryModel m = widget.model;
  BookEdition get b => widget.book;
  late final Future<EngineAvailability> engineAvailability = m
      .readingAvailability(b);

  WordRange _readingRange(WordRange visible) {
    final saved = m.bookmarks[b.id] ?? anchor;
    return WordRange(
      visible.contains(saved) ? saved : visible.start,
      visible.end,
    );
  }

  void _startRequestedReading(WordRange visible) {
    if (!_autoStartPending) return;
    _autoStartPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      setState(() => controls = true);
      await m.startReading(b, WordRange(anchor, visible.end));
      if (mounted && m.session?.active == true) {
        setState(() => controls = false);
      }
    });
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
      _autoStartPending = false;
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
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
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

  Future<void> go(PageLayout layout, int page, bool spread, {int? word}) async {
    var index = page.clamp(0, layout.pages.length - 1);
    if (spread) index = (index ~/ 2) * 2;
    setState(() => anchor = word ?? layout.pages[index].start);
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
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _autoStartPending = false;
          m.stopReading();
        }
      },
      child: Scaffold(
        backgroundColor: paper,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: LayoutBuilder(
              builder: (context, box) {
                final geometry = ReaderGeometry.forViewport(
                  Size(box.maxWidth, box.maxHeight),
                  m.fontSize,
                  MediaQuery.textScalerOf(context),
                );
                final spread = geometry.spread,
                    margin = geometry.margin,
                    spec = geometry.spec;
                final key =
                    '${spec.width.round()}:${spec.height.round()}:${spec.fontSize}:${spec.scale}:$spread';
                if (key != layoutKey) {
                  layoutKey = key;
                  pendingLayout = const TextPaginator().layout(b, spec);
                }
                return FutureBuilder<PageLayout>(
                  future: pendingLayout,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return Center(
                        child: Text(
                          m.t(
                            'Could not lay out the book',
                            'Не удалось разметить книгу',
                          ),
                        ),
                      );
                    if (snapshot.connectionState != ConnectionState.done ||
                        !snapshot.hasData)
                      return const Center(child: CircularProgressIndicator());
                    final layout = snapshot.data!, step = spread ? 2 : 1;
                    m.readerLayouts[b.id] = layout;
                    var page = layout.pageFor(anchor);
                    if (spread) page = (page ~/ 2) * 2;
                    final previous = page > 0,
                        next = page + step < layout.pages.length;
                    final visible = WordRange(
                      layout.pages[page].start,
                      layout
                          .pages[(page + step - 1).clamp(
                            0,
                            layout.pages.length - 1,
                          )]
                          .end,
                    );
                    _startRequestedReading(visible);
                    void turn(int delta) {
                      if ((delta < 0 && previous) || (delta > 0 && next)) {
                        go(layout, page + delta * step, spread);
                      }
                    }

                    void toggle() => setState(() => controls = !controls);
                    void tap(TapUpDetails event) {
                      final fraction = event.localPosition.dx / box.maxWidth;
                      if (fraction < .085 && previous) {
                        turn(-1);
                      } else if (fraction > .915 && next) {
                        turn(1);
                      } else {
                        toggle();
                      }
                    }

                    Widget sheets(int index) => Row(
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
                    return CallbackShortcuts(
                      bindings: {
                        const SingleActivator(
                          LogicalKeyboardKey.arrowLeft,
                        ): () =>
                            turn(-1),
                        const SingleActivator(
                          LogicalKeyboardKey.arrowRight,
                        ): () =>
                            turn(1),
                        const SingleActivator(LogicalKeyboardKey.escape): () {
                          if (controls) {
                            toggle();
                          } else {
                            Navigator.maybePop(context);
                          }
                        },
                        const SingleActivator(LogicalKeyboardKey.space): toggle,
                      },
                      child: Focus(
                        autofocus: true,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: Semantics(
                                label: m.t(
                                  'Book. Tap centre for controls, swipe or tap edge to turn page.',
                                  'Книга. Коснитесь центра для управления, листайте жестом или касанием края.',
                                ),
                                onTap: toggle,
                                customSemanticsActions: {
                                  if (previous)
                                    CustomSemanticsAction(
                                      label: m.t(
                                        'Previous page',
                                        'Предыдущая страница',
                                      ),
                                    ): () =>
                                        turn(-1),
                                  if (next)
                                    CustomSemanticsAction(
                                      label: m.t(
                                        'Next page',
                                        'Следующая страница',
                                      ),
                                    ): () =>
                                        turn(1),
                                },
                                child: PageTurnView(
                                  current: sheets(page),
                                  previous: previous
                                      ? sheets(page - step)
                                      : null,
                                  next: next ? sheets(page + step) : null,
                                  reduced:
                                      m.reduceMotion ||
                                      MediaQuery.disableAnimationsOf(context),
                                  spread: spread,
                                  pageKey: '$key:$page',
                                  paperColor: paper,
                                  onTurn: turn,
                                  onTapUp: tap,
                                ),
                              ),
                            ),
                            // Reading mode is intentionally quiet: one small accessible exit.
                            Positioned(
                              top: 2,
                              left: 2,
                              child: IconButton(
                                tooltip: m.t('Exit reading', 'Выйти из чтения'),
                                color: (dark ? Colors.white : ink).withValues(
                                  alpha: .55,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor:
                                      (dark ? Colors.black : Colors.white)
                                          .withValues(alpha: .16),
                                ),
                                iconSize: 18,
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.maybePop(context),
                              ),
                            ),
                            if (m.session?.active == true &&
                                m.session?.book.id == b.id &&
                                (m.demo || m.session!.listening))
                              Positioned(
                                top: 0,
                                right: controls ? 252 : 3,
                                child: ListeningWave(
                                  label: m.demo
                                      ? m.t(
                                          'Synthetic listening · Pause',
                                          'Демо-прослушивание · Пауза',
                                        )
                                      : m.t(
                                          'Microphone listening · Pause',
                                          'Микрофон слушает · Пауза',
                                        ),
                                  level: () => m.demo
                                      ? (m.demoPlaying ? .78 : 0)
                                      : (m.session?.microphoneLevel ?? 0),
                                  reduced:
                                      m.reduceMotion ||
                                      MediaQuery.disableAnimationsOf(context),
                                  dark: dark,
                                  onPause: m.stopReading,
                                ),
                              ),
                            // Demo identity never disappears, even in distraction-free mode.
                            if (m.demo)
                              Positioned(
                                top: 17,
                                left: 48,
                                child: Text(
                                  m.t('DEMO · Synthetic', 'ДЕМО · Симуляция'),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: (dark ? Colors.white : ink)
                                        .withValues(alpha: .6),
                                  ),
                                ),
                              ),
                            if (controls)
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Material(
                                  color: paper.withValues(alpha: .97),
                                  borderRadius: BorderRadius.circular(20),
                                  elevation: 3,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: m.t(
                                          'Text size',
                                          'Размер текста',
                                        ),
                                        icon: const Icon(Icons.text_fields),
                                        onPressed: () => showModalBottomSheet(
                                          context: context,
                                          builder: (_) => TextSettings(m),
                                        ),
                                      ),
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
                                                    go(
                                                      layout,
                                                      layout.pageFor(
                                                        c.range.start,
                                                      ),
                                                      spread,
                                                      word: c.range.start,
                                                    );
                                                    Navigator.pop(ctx);
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: m.t(
                                          'Previous page',
                                          'Предыдущая страница',
                                        ),
                                        onPressed: previous
                                            ? () => turn(-1)
                                            : null,
                                        icon: const Icon(Icons.chevron_left),
                                      ),
                                      IconButton(
                                        tooltip: m.t(
                                          'Next page',
                                          'Следующая страница',
                                        ),
                                        onPressed: next ? () => turn(1) : null,
                                        icon: const Icon(Icons.chevron_right),
                                      ),
                                      IconButton(
                                        tooltip: m.t(
                                          'Hide controls',
                                          'Скрыть управление',
                                        ),
                                        icon: const Icon(Icons.expand_more),
                                        onPressed: toggle,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (controls)
                              Positioned(
                                left: 12,
                                right: 12,
                                bottom: 12,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 580,
                                    ),
                                    child: _readingControls(paper, visible),
                                  ),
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
      ),
    );
  }

  Widget _readingControls(Color paper, WordRange visible) {
    final plan = m.planFor(b), coverage = m.coverage(b, day: m.today);
    return Material(
      color: paper.withValues(alpha: .97),
      elevation: 5,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    plan.status == PlanStatus.completed
                        ? m.t('Goal complete', 'План выполнен')
                        : m.hasData(b, day: m.today)
                        ? '${coverage.words.where(plan.range.contains).length} / ${plan.range.length} · ${goalPercent(plan, coverage)}%'
                        : m.t('Tracking unavailable', 'Нет измерений'),
                  ),
                ],
              ),
            if (m.demo)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: m.session?.active == true
                        ? m.stopReading
                        : () => m.startReading(b, _readingRange(visible)),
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
                  ),
                  PopupMenuButton<String>(
                    tooltip: m.t('Synthetic scenario', 'Демо-сценарий'),
                    icon: const Icon(Icons.science_outlined),
                    onSelected: (value) => m.playDemo(b, value, visible),
                    itemBuilder: (_) => [
                      for (final item in [
                        ('normal', m.t('Read next words', 'Следующие слова')),
                        ('120', '120'),
                        ('100', '100'),
                        ('80', '80'),
                        ('extra', m.t('150 beyond goal', '150 сверх цели')),
                        ('duplicate', m.t('Duplicate final', 'Повтор final')),
                        ('skip', m.t('Skip word', 'Пропуск слова')),
                        ('repeat', m.t('Read again', 'Перечитать')),
                        ('error', m.t('A reading error', 'Ошибка чтения')),
                        ('mismatch', m.t('Other voice', 'Другой голос')),
                        ('pending', m.t('Pending voice', 'Ожидание голоса')),
                      ])
                        PopupMenuItem(value: item.$1, child: Text(item.$2)),
                    ],
                  ),
                  Text(
                    m.t('Synthetic data', 'Данные симулированы'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              )
            else
              FutureBuilder<EngineAvailability>(
                future: engineAvailability,
                builder: (context, snapshot) {
                  if (m.readingBusy) {
                    return TextButton(
                      onPressed: m.stopReading,
                      child: Text(
                        m.t(
                          'Preparing or finishing local speech…',
                          'Подготовка или завершение распознавания…',
                        ),
                      ),
                    );
                  }
                  if (snapshot.data?.ready == true) {
                    return TextButton.icon(
                      onPressed: m.session?.active == true
                          ? m.stopReading
                          : () => m.startReading(b, _readingRange(visible)),
                      icon: Icon(
                        m.session?.active == true
                            ? Icons.pause_circle_outline
                            : Icons.mic_none,
                      ),
                      label: Text(
                        m.session?.active == true
                            ? m.t('Pause', 'Пауза')
                            : m.t('Start reading aloud', 'Начать чтение вслух'),
                      ),
                    );
                  }
                  final reason = snapshot.data?.reason;
                  if (reason == 'Local Parakeet model not installed') {
                    return Text(
                      m.t(
                        'Read freely · Install the local English speech model first',
                        'Свободное чтение · Сначала установите локальную английскую модель',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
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
            if (m.session?.error != null || m.readingError != null)
              Text(
                m.t(
                  'Reading interrupted; resume when ready',
                  'Чтение прервано; продолжите, когда будете готовы',
                ),
              ),
          ],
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
      padding: EdgeInsets.fromLTRB(margin, 36, margin, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (first) ...[
            SizedBox(
              height: 82,
              child: Row(
                children: [
                  SizedBox(
                    width: 68,
                    height: 74,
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
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      c.title,
                      style: TextStyle(
                        fontFamily: 'StorySerif',
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],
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
                '${index + 1}',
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

class TextSettings extends StatefulWidget {
  final StoryModel m;
  const TextSettings(this.m, {super.key});
  @override
  State<TextSettings> createState() => _TextSettingsState();
}

class _TextSettingsState extends State<TextSettings> {
  StoryModel get m => widget.m;
  late double draftSize = m.fontSize;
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
              value: draftSize,
              min: 16,
              max: 34,
              divisions: 9,
              label: draftSize.round().toString(),
              onChanged: (v) => setState(() => draftSize = v),
              onChangeEnd: (v) => m.settings(font: v),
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
