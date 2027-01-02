import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../application/app_model.dart';
import '../domain/book.dart';
import '../domain/reading.dart';
import '../domain/speech.dart';
import '../infrastructure/adapters.dart';
import 'book_art.dart';
import 'reader.dart';
import 'paginator.dart';

String _unitLabel(StoryModel m, GoalUnit unit) => switch (unit) {
  GoalUnit.words => m.t('Words', 'Слова'),
  GoalUnit.pages => m.t('Pages', 'Страницы'),
  GoalUnit.chapter => m.t('To chapter end', 'До конца главы'),
  GoalUnit.range => m.t('Selected range', 'Выбранный диапазон'),
};
String _planStatus(StoryModel m, PlanStatus status) => switch (status) {
  PlanStatus.active => m.t('Not completed', 'Не завершён'),
  PlanStatus.completed => m.t('Completed', 'Выполнен'),
  PlanStatus.cancelled => m.t('Cancelled', 'Отменён'),
  PlanStatus.replaced => m.t('Replaced', 'Заменён'),
};

class StoryApp extends StatefulWidget {
  final StoryModel model;
  const StoryApp(this.model, {super.key});
  @override
  State<StoryApp> createState() => _StoryAppState();
}

class _StoryAppState extends State<StoryApp> with WidgetsBindingObserver {
  StoryModel get model => widget.model;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      model.refresh();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (_, _) {
      final dark = model.palette == 'dark';
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'StoryLeaf',
        locale: Locale(model.language),
        supportedLocales: const [Locale('en'), Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: "StorySans",
          colorScheme: ColorScheme.fromSeed(
            seedColor: forest,
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          scaffoldBackgroundColor: dark ? const Color(0xff24241e) : cream,
          appBarTheme: AppBarTheme(
            backgroundColor: dark ? const Color(0xff24241e) : cream,
            surfaceTintColor: Colors.transparent,
          ),
          cardTheme: CardThemeData(
            color: dark ? const Color(0xff34342b) : const Color(0xfffffbf2),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        ),
        home: model.profile == null ? Welcome(model) : LibraryScreen(model),
      );
    },
  );
}

class Welcome extends StatefulWidget {
  final StoryModel m;
  const Welcome(this.m, {super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  final name = TextEditingController(), pin = TextEditingController();
  String? error;
  bool busy = false;
  @override
  void dispose() {
    name.dispose();
    pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.menu_book_rounded, size: 60, color: forest),
                  const SizedBox(height: 10),
                  const Text(
                    'StoryLeaf',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'StorySerif',
                      fontSize: 42,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    m.t(
                      'A little room for big stories',
                      'Маленький мир больших историй',
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (m.demo)
                    const Text(
                      'DEMO · Synthetic data',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: forest),
                    ),
                  const SizedBox(height: 26),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'ru', label: Text('Русский')),
                    ],
                    selected: {m.language},
                    onSelectionChanged: (v) => m.settings(language: v.first),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    m.t(
                      'A parent sets up a local profile. No account, no cloud, no recorded voice. Automatic recognition is not available in the ordinary build.',
                      'Родитель создаёт локальный профиль. Без аккаунта, облака и записи голоса. Автоматическое распознавание в обычной сборке недоступно.',
                    ),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: name,
                    decoration: InputDecoration(
                      labelText: m.t(
                        'Child’s nickname',
                        'Имя или псевдоним ребёнка',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pin,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: m.t(
                        'Parent PIN (4–8 digits)',
                        'PIN родителя (4–8 цифр)',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (name.text.trim().isEmpty) {
                              setState(
                                () => error = m.t(
                                  'Enter a nickname',
                                  'Введите имя',
                                ),
                              );
                              return;
                            }
                            setState(() => busy = true);
                            try {
                              await m.createProfile(name.text, pin.text);
                            } catch (_) {
                              if (mounted) {
                                setState(
                                  () => error = m.t(
                                    'Use a 4–8 digit PIN',
                                    'Введите PIN из 4–8 цифр',
                                  ),
                                );
                              }
                            }
                            if (mounted) setState(() => busy = false);
                          },
                    child: Text(m.t('Open our library', 'Открыть библиотеку')),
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

class LibraryScreen extends StatelessWidget {
  final StoryModel m;
  const LibraryScreen(this.m, {super.key});
  Future<void> read(
    BuildContext c,
    BookEdition book, {
    int? word,
    bool readAloud = false,
  }) async {
    final start = (word ?? m.bookmarks[book.id] ?? 0).clamp(
      0,
      book.words.length - 1,
    );
    await m.bookmark(book, start);
    if (c.mounted) {
      Navigator.push(
        c,
        MaterialPageRoute(
          builder: (_) =>
              ReaderScreen(m, book, startWord: start, readAloud: readAloud),
        ),
      );
    }
  }

  Future<void> openParent(BuildContext c) async {
    if (!m.parent) {
      final code = TextEditingController();
      final ok = await showDialog<String>(
        context: c,
        builder: (ctx) => AlertDialog(
          title: Text(m.t('Parent area', 'Родительский режим')),
          content: TextField(
            controller: code,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'PIN'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, "reset"),
              child: Text(m.t('Forgot PIN', 'Забыли PIN?')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, "cancel"),
              child: Text(m.t('Cancel', 'Отмена')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, "unlock"),
              child: Text(m.t('Unlock', 'Войти')),
            ),
          ],
        ),
      );
      final v = code.text;
      code.dispose();
      if (ok == "reset" && c.mounted) {
        final confirm = await showDialog<bool>(
          context: c,
          builder: (ctx) => AlertDialog(
            title: Text(
              m.t('Erase all local data?', 'Удалить все локальные данные?'),
            ),
            content: Text(
              m.t(
                'This removes the profile, reading evidence, plans and voice template. This cannot be undone.',
                'Профиль, чтение, планы и голосовой шаблон будут удалены безвозвратно.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(m.t('Cancel', 'Отмена')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  m.t('Erase and start again', 'Стереть и начать заново'),
                ),
              ),
            ],
          ),
        );
        if (confirm == true) {
          try {
            await m.reset(confirmedLostPin: true);
          } catch (_) {
            if (c.mounted)
              ScaffoldMessenger.of(c).showSnackBar(
                SnackBar(
                  content: Text(
                    m.t(
                      'Could not erase secure storage. Try again.',
                      'Не удалось очистить защищённое хранилище. Повторите попытку.',
                    ),
                  ),
                ),
              );
          }
        }
        return;
      }
      if (ok != "unlock") return;
      if (!await m.unlock(v)) {
        if (c.mounted) {
          ScaffoldMessenger.of(c).showSnackBar(
            SnackBar(
              content: Text(
                m.t(
                  'Incorrect PIN or temporarily locked',
                  'Неверный PIN или временная блокировка',
                ),
              ),
            ),
          );
        }
        return;
      }
    }
    if (c.mounted) {
      await Navigator.push(
        c,
        MaterialPageRoute(builder: (_) => ParentScreen(m)),
      );
      m.lock();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.eco_rounded, color: forest),
          SizedBox(width: 8),
          Text(
            'StoryLeaf',
            style: TextStyle(fontFamily: 'StorySerif', fontSize: 24),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: m.t('Reading settings', 'Настройки чтения'),
          onPressed: () => showModalBottomSheet(
            context: context,
            builder: (_) => SettingsPanel(m),
          ),
          icon: const Icon(Icons.settings_outlined),
        ),
        IconButton(
          tooltip: m.t('Parent area', 'Родительский режим'),
          onPressed: () => openParent(context),
          icon: const Icon(Icons.lock_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              if (m.demo) const DemoLabel(),
              Text(
                m.t('Hello, ${m.profile!.name}', 'Привет, ${m.profile!.name}'),
                style: const TextStyle(
                  fontFamily: 'StorySerif',
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                m.t(
                  'What story shall we read today?',
                  'Какую историю прочитаем сегодня?',
                ),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              if (m.lastBook != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        SizedBox(width: 92, child: BookCover(m.lastBook!)),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.t(
                                  'PICK UP WHERE YOU LEFT OFF',
                                  'ПРОДОЛЖИМ ИСТОРИЮ',
                                ),
                                style: const TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 1.2,
                                  color: forest,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                m.lastBook!.title,
                                style: const TextStyle(
                                  fontFamily: 'StorySerif',
                                  fontSize: 21,
                                ),
                              ),
                              if (m.planFor(m.lastBook!) case final plan?)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: GoalBar(m, m.lastBook!, plan),
                                ),
                              FilledButton.icon(
                                onPressed: () => read(context, m.lastBook!),
                                icon: const Icon(Icons.menu_book),
                                label: Text(
                                  m.t('Continue reading', 'Продолжить чтение'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              Text(
                m.t('Your bookshelf', 'Твоя книжная полка'),
                style: const TextStyle(fontFamily: 'StorySerif', fontSize: 24),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (ctx, b) => Wrap(
                  spacing: 18,
                  runSpacing: 20,
                  children: [
                    for (final book in m.books)
                      SizedBox(
                        width: ((b.maxWidth - 18) / 2).clamp(120, 285),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => BookDetails(
                                m,
                                book,
                                onRead: (c, w) => read(c, book, word: w),
                                onReadAloud: (c) =>
                                    read(c, book, readAloud: true),
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BookCover(book),
                              const SizedBox(height: 11),
                              Text(
                                book.title,
                                style: const TextStyle(
                                  fontFamily: 'StorySerif',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${book.author} · ${book.language.name.toUpperCase()}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 5),
                              if (m.hasData(book))
                                LinearProgressIndicator(
                                  value:
                                      m.coverage(book).words.length /
                                      book.words.length,
                                  minHeight: 4,
                                )
                              else
                                Text(
                                  m.t('Ready to read', 'Готова к чтению'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              if (m.planFor(book) case final plan?)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: GoalBar(m, book, plan),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                m.t(
                  'Your stories and reading position stay on this device.',
                  'Книги и место чтения остаются на этом устройстве.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class DemoLabel extends StatelessWidget {
  const DemoLabel({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: 10),
    child: Chip(
      avatar: Icon(Icons.science_outlined),
      label: Text('DEMO · Synthetic data / Данные симулированы'),
    ),
  );
}

class GoalBar extends StatelessWidget {
  final StoryModel m;
  final BookEdition b;
  final DailyPlan plan;
  const GoalBar(this.m, this.b, this.plan, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = m.coverage(b, day: m.today), pct = goalPercent(plan, c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          plan.status == PlanStatus.completed
              ? m.t('Today’s goal complete', 'План выполнен')
              : m.t('Today’s goal', 'План на сегодня'),
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: pct / 100,
          minHeight: 6,
          borderRadius: BorderRadius.circular(8),
        ),
        Text(
          m.hasData(b, day: m.today)
              ? '${c.words.where(plan.range.contains).length} / ${plan.range.length} · $pct%'
              : plan.status == PlanStatus.completed
              ? '100%'
              : m.t('Tracking unavailable', 'Нет автоматического отслеживания'),
          style: const TextStyle(fontSize: 11),
        ),
      ],
    );
  }
}

class BookDetails extends StatelessWidget {
  final StoryModel m;
  final BookEdition b;
  final Future<void> Function(BuildContext, int?) onRead;
  final Future<void> Function(BuildContext) onReadAloud;
  const BookDetails(
    this.m,
    this.b, {
    super.key,
    required this.onRead,
    required this.onReadAloud,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(b.title)),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (m.demo) const DemoLabel(),
        Center(child: SizedBox(width: 170, child: BookCover(b))),
        const SizedBox(height: 14),
        Center(child: Text(b.author)),
        Center(child: Text('${b.words.length} ${m.t('words', 'слов')}')),
        const SizedBox(height: 14),
        if (m.demo)
          FilledButton.icon(
            onPressed: () => onRead(context, null),
            icon: const Icon(Icons.menu_book),
            label: Text(m.t('Read', 'Читать')),
          )
        else
          FutureBuilder<EngineAvailability>(
            future: m.readingAvailability(b),
            builder: (context, snapshot) {
              final ready = snapshot.data?.ready == true;
              return Column(
                children: [
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => onRead(context, null),
                        icon: const Icon(Icons.menu_book),
                        label: Text(m.t('Read', 'Читать')),
                      ),
                      OutlinedButton.icon(
                        onPressed: ready ? () => onReadAloud(context) : null,
                        icon: const Icon(Icons.mic_none),
                        label: Text(m.t('Read aloud', 'Читать вслух')),
                      ),
                    ],
                  ),
                  if (!ready &&
                      snapshot.connectionState == ConnectionState.done)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        snapshot.data?.reason ==
                                'Local Parakeet model not installed'
                            ? m.t(
                                'Install the local English speech model first',
                                'Сначала установите локальную английскую модель',
                              )
                            : m.t(
                                'Automatic tracking unavailable',
                                'Автоматическое отслеживание недоступно',
                              ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 18),
        Text(
          m.t('Contents', 'Оглавление'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final chapter in b.chapters)
          ListTile(
            title: Text(chapter.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onRead(context, chapter.range.start),
          ),
      ],
    ),
  );
}

class SettingsPanel extends StatelessWidget {
  final StoryModel m;
  const SettingsPanel(this.m, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (_, _) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'en', label: Text('English')),
              ButtonSegment(value: 'ru', label: Text('Русский')),
            ],
            selected: {m.language},
            onSelectionChanged: (v) => m.settings(language: v.first),
          ),
          TextSettings(m),
        ],
      ),
    ),
  );
}

class ParentScreen extends StatefulWidget {
  final StoryModel m;
  const ParentScreen(this.m, {super.key});
  @override
  State<ParentScreen> createState() => _ParentScreenState();
}

class _ParentScreenState extends State<ParentScreen> {
  late StoryModel m = widget.m;
  late BookEdition b = m.lastBook ?? m.books.first;
  int days = 7;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (_, _) {
      final p = m.planFor(b),
          c = m.coverage(b),
          today = m.coverage(b, day: m.today);
      return Scaffold(
        appBar: AppBar(
          title: Text(m.t('Parent dashboard', 'Родительский дашборд')),
          actions: [
            IconButton(
              tooltip: m.t('Privacy and voice', 'Конфиденциальность и голос'),
              icon: const Icon(Icons.verified_user_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PrivacyScreen(m)),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (m.demo) const DemoLabel(),
                  DropdownButtonFormField<BookEdition>(
                    initialValue: b,
                    decoration: InputDecoration(
                      labelText: m.t('Book', 'Книга'),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final book in m.books)
                        DropdownMenuItem(
                          value: book,
                          child: Text(
                            book.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => b = v);
                    },
                    isExpanded: true,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          SizedBox(width: 70, child: BookCover(b)),
                          const SizedBox(width: 15),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.title,
                                  style: const TextStyle(
                                    fontFamily: 'StorySerif',
                                    fontSize: 22,
                                  ),
                                ),
                                Text(
                                  '${b.author} · ${b.language.name.toUpperCase()}',
                                ),
                                Text(
                                  m.hasData(b)
                                      ? '${c.words.length} / ${b.words.length} ${m.t('words', 'слов')} · ${(100 * c.words.length / b.words.length).round()}%'
                                      : m.t(
                                          'No measured reading yet',
                                          'Нет измеренных данных',
                                        ),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                LinearProgressIndicator(
                                  value: c.words.length / b.words.length,
                                  minHeight: 7,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (ctx, box) {
                      final left = _stats(
                        m.t('Today', 'Сегодня'),
                        m.hasData(b, day: m.today) ? today.words.length : null,
                        m.hasData(b, day: m.today, errors: true)
                            ? today.errors.length
                            : null,
                      );
                      final right = _stats(
                        m.t('All time', 'За всё время'),
                        m.hasData(b) ? c.words.length : null,
                        m.hasData(b, errors: true) ? m.lifetimeErrors(b) : null,
                      );
                      return box.maxWidth > 540
                          ? Row(
                              children: [
                                Expanded(child: left),
                                Expanded(child: right),
                              ],
                            )
                          : Column(children: [left, right]);
                    },
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.t('Daily reading', 'Чтение по дням'),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              SegmentedButton<int>(
                                segments: const [
                                  ButtonSegment(value: 7, label: Text('7')),
                                  ButtonSegment(value: 30, label: Text('30')),
                                ],
                                selected: {days},
                                onSelectionChanged: (v) =>
                                    setState(() => days = v.first),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (_, chartBounds) {
                              if (chartBounds.maxWidth >= 620) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: _chart(false)),
                                    const SizedBox(width: 20),
                                    Expanded(child: _chart(true)),
                                  ],
                                );
                              }
                              return Column(
                                children: [
                                  _chart(false),
                                  const SizedBox(height: 18),
                                  _chart(true),
                                ],
                              );
                            },
                          ),
                          if ((m.measurementStates[b.id]?.values.contains(
                                    Measurement.partial,
                                  ) ??
                                  false) ||
                              (m.errorStates[b.id]?.values.contains(
                                    Measurement.partial,
                                  ) ??
                                  false))
                            Text(
                              m.t(
                                'Some sessions were interrupted; measured totals may be partial.',
                                'Часть сеансов прервана; измеренные итоги могут быть неполными.',
                              ),
                            ),
                          Text(
                            m.t(
                              'Estimated speech-recognition errors; uncertainty is possible.',
                              'Предполагаемые ошибки по распознаванию; возможны неточности.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.t('Today’s plan', 'План на сегодня'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (p == null)
                            Text(
                              m.t(
                                'No plan. Reading is always free.',
                                'Без плана. Чтение всегда свободно.',
                              ),
                            )
                          else ...[
                            GoalBar(m, b, p),
                            if (m.planDecision(b, p) ==
                                CompletionDecision.needsReview)
                              Text(
                                m.t(
                                  'Needs review: voice result not confirmed',
                                  'Требуется проверка: голос не подтверждён',
                                ),
                              ),
                            if (m.planDecision(b, p) ==
                                CompletionDecision.unavailable)
                              Text(
                                m.t(
                                  'Automatic measurement unavailable',
                                  'Автоматическое измерение недоступно',
                                ),
                              ),
                            Text(
                              '${_unitLabel(m, p.unit)}: ${p.amount} · ${p.range.length} ${m.t('words', 'слов')}',
                            ),
                            if (p.kind == CompletionKind.parent)
                              Text(
                                m.t(
                                  'Confirmed by parent',
                                  'Подтверждено родителем',
                                ),
                              ),
                            Text(
                              p.voiceRequired
                                  ? m.t(
                                      'Voice check requested; qualified: ${today.qualified.where(p.range.contains).length}',
                                      'Голос включён; подтверждено: ${today.qualified.where(p.range.contains).length}',
                                    )
                                  : m.t(
                                      'Voice not checked',
                                      'Голос не проверялся',
                                    ),
                            ),
                            if (p.status == PlanStatus.completed)
                              Text(
                                m.t(
                                  'Outside goal: ${today.words.where((n) => !p.range.contains(n)).length} words',
                                  'Вне плана: ${today.words.where((n) => !p.range.contains(n)).length} слов',
                                ),
                              ),
                          ],
                          Wrap(
                            spacing: 8,
                            runSpacing: 5,
                            children: [
                              FilledButton(
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) => PlanDialog(m, b),
                                ),
                                child: Text(
                                  p == null
                                      ? m.t('Assign goal', 'Назначить план')
                                      : m.t('Change goal', 'Изменить план'),
                                ),
                              ),
                              if (p != null && p.status == PlanStatus.active)
                                OutlinedButton(
                                  onPressed: () => m.confirm(p),
                                  child: Text(
                                    m.t(
                                      'Confirm manually',
                                      'Подтвердить вручную',
                                    ),
                                  ),
                                ),
                              if (p != null)
                                TextButton(
                                  onPressed: () => m.cancelPlan(p),
                                  child: Text(
                                    m.t('Cancel goal', 'Отменить план'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  ExpansionTile(
                    title: Text(m.t('Reading sessions', 'История сеансов')),
                    children: [
                      for (final session in m.sessionHistory.where(
                        (x) => x['edition'] == b.id,
                      ))
                        ListTile(
                          title: Text(
                            DateTime.parse(session['started'] as String)
                                .toLocal()
                                .toString()
                                .substring(0, 16),
                          ),
                          subtitle: Text(
                            session['status'] == 'finished'
                                ? m.t('Finished', 'Завершён')
                                : m.t(
                                    'Interrupted or ongoing',
                                    'Прерван или продолжается',
                                  ),
                          ),
                        ),
                    ],
                  ),
                  ExpansionTile(
                    title: Text(m.t('Goal history', 'История планов')),
                    children: [
                      for (final plan in m.history.where(
                        (x) => x.edition == b.id,
                      ))
                        ListTile(
                          title: Text(
                            '${plan.date} · ${plan.range.length} ${m.t('words', 'слов')}',
                          ),
                          subtitle: Text(
                            '${_planStatus(m, plan.status)} · ${m.t('revision', 'версия')} ${plan.revision}',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  Widget _stats(String title, int? words, int? errors) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _metric(words, m.t('Words', 'Слова'), forest)),
              Expanded(
                child: _metric(
                  errors,
                  m.t('Estimated errors', 'Предполагаемые ошибки'),
                  const Color(0xffab7a38),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  Widget _metric(int? value, String label, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value?.toString() ?? '—',
        style: TextStyle(
          fontSize: 29,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
  Widget _chart(bool errors) {
    final dates = [
      for (var i = days - 1; i >= 0; i--) LocalDay.subtract(m.today, i),
    ];
    final values = [
      for (final date in dates)
        m.hasData(b, day: date, errors: errors)
            ? (errors
                  ? m.coverage(b, day: date).errors.length
                  : m.coverage(b, day: date).words.length)
            : null,
    ];
    final max = values.whereType<int>().fold(1, (a, v) => a > v ? a : v);
    final color = errors ? const Color(0xffab7a38) : forest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          errors
              ? m.t('Estimated errors', 'Предполагаемые ошибки')
              : m.t('Words read', 'Прочитано слов'),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 105,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, value) in values.indexed)
                Expanded(
                  child: InkWell(
                    onTap: () {
                      final d = dates[i], cv = m.coverage(b, day: d);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '$d · ${m.t('Words', 'Слова')}: ${m.hasData(b, day: d) ? cv.words.length : '—'} · ${m.t('Errors', 'Ошибки')}: ${m.hasData(b, day: d, errors: true) ? cv.errors.length : '—'}',
                          ),
                        ),
                      );
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          width: days == 7 ? 18 : 5,
                          height: value == null ? 2 : (value / max * 83 + 2),
                          decoration: BoxDecoration(
                            color: value == null
                                ? Colors.grey.withValues(alpha: .3)
                                : color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        if (days == 7 || i % 5 == 0)
                          Text(
                            dates[i].substring(8),
                            style: const TextStyle(fontSize: 9),
                          )
                        else
                          const SizedBox(height: 13),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class PlanDialog extends StatefulWidget {
  final StoryModel m;
  final BookEdition b;
  const PlanDialog(this.m, this.b, {super.key});
  @override
  State<PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<PlanDialog> {
  GoalUnit unit = GoalUnit.words;
  late final start = TextEditingController(
    text: '${(widget.m.bookmarks[widget.b.id] ?? 0) + 1}',
  );
  final amount = TextEditingController(text: '300'),
      end = TextEditingController(text: '300');
  WordRange? preview;
  String? error;
  bool busy = false, shortened = false;
  @override
  void dispose() {
    start.dispose();
    amount.dispose();
    end.dispose();
    super.dispose();
  }

  Future<void> calculate() async {
    setState(() => busy = true);
    try {
      final s = int.parse(start.text) - 1;
      final n = unit == GoalUnit.words || unit == GoalUnit.pages
          ? int.parse(amount.text)
          : 1;
      final mq = MediaQuery.of(context);
      PageLayout? layout = widget.m.readerLayouts[widget.b.id];
      final m = widget.m;
      if (unit == GoalUnit.pages) {
        // Use the reader's exact last measured layout if the width/font still
        // match. Otherwise prepare its geometry for current device dimensions.
        final available = Size(
          mq.size.width - 8 - mq.padding.horizontal,
          mq.size.height - 8 - mq.padding.vertical,
        );
        final geometry = ReaderGeometry.forViewport(
          available,
          m.fontSize,
          mq.textScaler,
        );
        if (layout?.spec == null ||
            (layout!.spec!.width - geometry.spec.width).abs() > 10 ||
            layout.spec!.fontSize != m.fontSize) {
          layout = await const TextPaginator().layout(widget.b, geometry.spec);
        }
      }
      final stop = int.tryParse(end.text);
      final result = goalRange(widget.b, s, unit, n, layout: layout, end: stop);
      final reducedGoal = switch (unit) {
        GoalUnit.words => result.length < n,
        GoalUnit.pages => layout!.pages.length - layout.pageFor(s) < n,
        GoalUnit.range => stop! > widget.b.words.length,
        GoalUnit.chapter => false,
      };
      if (mounted) {
        setState(() {
          preview = result;
          shortened = reducedGoal;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = widget.m.t(
            'Choose a non-empty range in the book',
            'Выберите непустой диапазон книги',
          );
          preview = null;
        });
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return AlertDialog(
      title: Text(m.t('Today’s reading plan', 'План чтения на сегодня')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${widget.b.title} · ${m.today}'),
              if (m.current != null && m.current!.edition != widget.b.id)
                Text(
                  m.t(
                    'This will replace the current goal.',
                    'Это заменит текущий план.',
                  ),
                ),
              DropdownButtonFormField<GoalUnit>(
                initialValue: unit,
                items: [
                  for (final item in GoalUnit.values)
                    DropdownMenuItem(
                      value: item,
                      child: Text(switch (item) {
                        GoalUnit.words => m.t('Next words', 'Следующие слова'),
                        GoalUnit.pages => m.t(
                          'Next pages',
                          'Следующие страницы',
                        ),
                        GoalUnit.chapter => m.t(
                          'To chapter end',
                          'До конца главы',
                        ),
                        GoalUnit.range => m.t('Custom range', 'Диапазон'),
                      }),
                    ),
                ],
                onChanged: (v) => setState(() {
                  unit = v!;
                  preview = null;
                }),
              ),
              TextField(
                controller: start,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: m.t(
                    'Start at word (1 = first)',
                    'Начать со слова (1 = первое)',
                  ),
                ),
                onChanged: (_) => setState(() => preview = null),
              ),
              if (unit == GoalUnit.words || unit == GoalUnit.pages)
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: m.t('Amount', 'Количество'),
                  ),
                  onChanged: (_) => setState(() => preview = null),
                ),
              if (unit == GoalUnit.range)
                TextField(
                  controller: end,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: m.t(
                      'Last word (included)',
                      'Последнее слово (включительно)',
                    ),
                  ),
                  onChanged: (_) => setState(() => preview = null),
                ),
              const SizedBox(height: 10),
              if (error != null) Text(error!),
              if (preview case final p?) ...[
                Text(
                  '${p.length} ${m.t('words', 'слов')} · ${p.start + 1}–${p.end}',
                ),
                Text(
                  widget.b.text(
                    WordRange(p.start, (p.start + 12).clamp(p.start, p.end)),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  m.t('Ends with:', 'Заканчивается:'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  widget.b.text(
                    WordRange((p.end - 10).clamp(p.start, p.end - 1), p.end),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (shortened)
                  Text(
                    m.t(
                      'End of book: confirm shorter goal.',
                      'Конец книги: подтвердите меньший объём.',
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(m.t('Cancel', 'Отмена')),
        ),
        if (preview == null)
          FilledButton(
            onPressed: busy ? null : calculate,
            child: Text(m.t('Preview', 'Предпросмотр')),
          )
        else
          FilledButton(
            onPressed: () async {
              await m.assign(
                widget.b,
                preview!,
                unit,
                unit == GoalUnit.words || unit == GoalUnit.pages
                    ? int.parse(amount.text)
                    : preview!.length,
              );
              if (context.mounted) Navigator.pop(context);
            },
            child: Text(m.t('Confirm goal', 'Подтвердить план')),
          ),
      ],
    );
  }
}

class PrivacyScreen extends StatefulWidget {
  final StoryModel m;
  const PrivacyScreen(this.m, {super.key});
  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen>
    with WidgetsBindingObserver {
  MicrophoneSource? mic;
  double level = 0;
  bool listening = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    mic?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      mic?.stop();
      if (mounted) setState(() => listening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return Scaffold(
      appBar: AppBar(
        title: Text(m.t('Privacy and voice', 'Конфиденциальность и голос')),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: m,
          builder: (_, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (m.demo) const DemoLabel(),
              Text(
                m.profile?.name ?? '',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                m.t(
                  'Voice comparison is optional, local and experimental. It does not prove identity. No recordings are stored.',
                  'Сравнение голоса добровольное, локальное и экспериментальное. Оно не доказывает личность. Записи не сохраняются.',
                ),
              ),
              SwitchListTile(
                value: m.profile?.voiceRequired ?? false,
                onChanged: (value) async {
                  if (value) {
                    final consent = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(
                          m.t('Voice consent', 'Согласие на проверку голоса'),
                        ),
                        content: Text(
                          m.t(
                            'I understand the optional local biometric template and can revoke consent at any time.',
                            'Я понимаю назначение локального биометрического шаблона и могу отозвать согласие в любое время.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(m.t('Cancel', 'Отмена')),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(m.t('Agree', 'Согласен')),
                          ),
                        ],
                      ),
                    );
                    if (consent != true) return;
                  }
                  try {
                    await m.setVoice(value);
                  } catch (_) {
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            m.t(
                              'Voice setting could not be saved',
                              'Не удалось сохранить настройку голоса',
                            ),
                          ),
                        ),
                      );
                  }
                },
                title: Text(
                  m.t('Optional voice verification', 'Проверка голоса'),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.t('Voice enrollment', 'Регистрация голоса'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      FutureBuilder(
                        future: m.profile == null
                            ? null
                            : m.templates.load(m.profile!.id),
                        builder: (ctx, snap) => Text(
                          !m.demo
                              ? m.t(
                                  'Engine unavailable · registration disabled',
                                  'Движок недоступен · Регистрация выключена',
                                )
                              : snap.hasData
                              ? m.t(
                                  'Synthetic template ready',
                                  'Синтетический шаблон готов',
                                )
                              : m.t('No demo template', 'Нет демо-шаблона'),
                        ),
                      ),
                      if (m.enrolling) const LinearProgressIndicator(),
                      if (m.enrollmentProgress case final progress?)
                        Text(
                          '${progress.sufficientSpeech.inSeconds}s · ${progress.status}',
                        ),
                      if (m.enrollmentError case final error?) Text(error),
                      if (m.demo)
                        FilledButton(
                          onPressed:
                              m.profile?.voiceRequired == true && !m.enrolling
                              ? m.enrollDemo
                              : null,
                          child: Text(
                            m.t('Run synthetic enrollment', 'Демо-регистрация'),
                          ),
                        ),
                      TextButton(
                        onPressed: () async {
                          try {
                            await m.setVoice(false);
                          } catch (_) {
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    m.t(
                                      'Template could not be deleted',
                                      'Не удалось удалить шаблон',
                                    ),
                                  ),
                                ),
                              );
                          }
                        },
                        child: Text(
                          m.t(
                            'Delete template and revoke consent',
                            'Удалить шаблон и отозвать согласие',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (const bool.fromEnvironment('STORYLEAF_MIC_TEST') && !m.demo)
                DeveloperMic(m),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(
                        m.t('Erase local data?', 'Удалить локальные данные?'),
                      ),
                      content: Text(
                        m.t(
                          'Profile, plans, progress and voice template will be removed.',
                          'Профиль, планы, прогресс и шаблон голоса будут удалены.',
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(m.t('Cancel', 'Отмена')),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(m.t('Erase', 'Удалить')),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    try {
                      await m.reset();
                    } catch (_) {
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              m.t(
                                'Could not erase secure storage. Try again.',
                                'Не удалось очистить защищённое хранилище. Повторите попытку.',
                              ),
                            ),
                          ),
                        );
                      return;
                    }
                    if (context.mounted) {
                      Navigator.popUntil(context, (route) => route.isFirst);
                    }
                  }
                },
                child: Text(
                  m.t('Erase all local data', 'Удалить все локальные данные'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeveloperMic extends StatefulWidget {
  final StoryModel m;
  const DeveloperMic(this.m, {super.key});
  @override
  State<DeveloperMic> createState() => _DeveloperMicState();
}

class _DeveloperMicState extends State<DeveloperMic>
    with WidgetsBindingObserver {
  final mic = MicrophoneSource();
  bool running = false;
  double level = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    mic.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      mic.stop();
      if (mounted) setState(() => running = false);
    }
  }

  Future<void> toggle() async {
    if (running) {
      await mic.stop();
      if (mounted) setState(() => running = false);
      return;
    }
    setState(() => running = true);
    try {
      await for (final c in mic.start(const AudioConfig('developer', 1))) {
        if (!mounted) break;
        final peak = c.pcm.fold(0, (a, v) => a > v.abs() ? a : v.abs());
        setState(() => level = peak / 32768);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Permission denied or audio unavailable');
      }
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        widget.m.t(
          'Developer microphone test · no progress',
          'Тест микрофона · без учёта прогресса',
        ),
      ),
      LinearProgressIndicator(value: level),
      if (error != null) Text(error!),
      OutlinedButton(
        onPressed: toggle,
        child: Text(
          running
              ? widget.m.t('Stop', 'Стоп')
              : widget.m.t('Start microphone', 'Включить микрофон'),
        ),
      ),
    ],
  );
}
