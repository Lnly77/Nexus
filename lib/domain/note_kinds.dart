/// The catalog of note types ("marks"). A type decides which extra fields a
/// note has, whether it has a date or a status, what text template a new note
/// starts with and which diagrams make sense for a collection of such notes.
/// Pure data: icons live in the UI layer (`note_kind_icons.dart`).
enum FieldType { text, number, date, url, choice, rating }

class FieldDef {
  const FieldDef(this.key, this.label, this.type, {this.choices = const [], this.unit});

  final String key;
  final String label;
  final FieldType type;
  final List<String> choices;
  final String? unit;
}

enum KindGroup {
  time('Время и дела'),
  thoughts('Мысли'),
  people('Люди и места'),
  sources('Источники'),
  life('Быт'),
  study('Учёба');

  const KindGroup(this.title);
  final String title;
}

class NoteKind {
  const NoteKind(
    this.id,
    this.name,
    this.group, {
    this.fields = const [],
    this.hasDate = false,
    this.hasStatus = false,
    this.repeatable = false,
    this.template = '',
    this.diagram,
    this.dateLabel = 'Дата',
  });

  final String id;
  final String name;
  final KindGroup group;
  final List<FieldDef> fields;

  /// The note has a date and time (an event, a due date, a birthday).
  final bool hasDate;
  final String dateLabel;

  /// The note goes through statuses (open, in progress, done, ...).
  final bool hasStatus;
  final bool repeatable;

  /// Text a new note of this type starts with (when the body is empty).
  final String template;

  /// Which diagram family suits a collection of these notes:
  /// status, money, series, habit, rating.
  final String? diagram;
}

class NoteStatus {
  static const open = 'open';
  static const inProgress = 'in_progress';
  static const waiting = 'waiting';
  static const done = 'done';
  static const cancelled = 'cancelled';

  static const all = [open, inProgress, waiting, done, cancelled];

  static String label(String s) => switch (s) {
        open => 'Открыто',
        inProgress => 'В работе',
        waiting => 'Ждёт',
        done => 'Выполнено',
        cancelled => 'Отменено',
        _ => s,
      };

  static bool isFinished(String s) => s == done || s == cancelled;
}

class NoteKinds {
  static const _priority = FieldDef('priority', 'Важность', FieldType.choice, choices: ['низкая', 'обычная', 'высокая']);
  static const _person = FieldDef('person', 'Человек', FieldType.text);
  static const _place = FieldDef('place', 'Место', FieldType.text);
  static const _url = FieldDef('url', 'Ссылка', FieldType.url);
  static const _rating = FieldDef('rating', 'Оценка', FieldType.rating);

  static const all = <NoteKind>[
    // time and tasks
    NoteKind('event', 'Событие', KindGroup.time, hasDate: true, repeatable: true, fields: [_place]),
    NoteKind('task', 'Задача', KindGroup.time,
        hasDate: true, hasStatus: true, dateLabel: 'Срок', diagram: 'status', fields: [_priority]),
    NoteKind('meeting', 'Встреча', KindGroup.time,
        hasDate: true, repeatable: true, fields: [_place, _person],
        template: 'Повестка:\n\nРешения:\n'),
    NoteKind('habit', 'Привычка', KindGroup.time, repeatable: true, diagram: 'habit',
        fields: [FieldDef('target', 'Как часто', FieldType.text)]),
    NoteKind('goal', 'Цель', KindGroup.time,
        hasDate: true, hasStatus: true, dateLabel: 'К сроку', diagram: 'status',
        fields: [FieldDef('progress', 'Прогресс', FieldType.number, unit: '%')]),
    NoteKind('project', 'Проект', KindGroup.time,
        hasDate: true, hasStatus: true, dateLabel: 'Срок', diagram: 'status'),
    NoteKind('schedule', 'Расписание', KindGroup.time, hasDate: true, repeatable: true,
        fields: [_place, FieldDef('teacher', 'Преподаватель', FieldType.text)]),
    NoteKind('journal', 'Дневник', KindGroup.time, diagram: 'series',
        fields: [FieldDef('mood', 'Настроение', FieldType.rating)]),
    // thoughts
    NoteKind('note', 'Заметка', KindGroup.thoughts),
    NoteKind('idea', 'Идея', KindGroup.thoughts, hasStatus: true, fields: [FieldDef('potential', 'Потенциал', FieldType.rating)]),
    NoteKind('question', 'Вопрос', KindGroup.thoughts, hasStatus: true, template: 'Что именно непонятно:\n\nЧто уже известно:\n'),
    NoteKind('decision', 'Решение', KindGroup.thoughts, template: 'Что решил:\n\nПочему:\n\nАльтернативы:\n'),
    NoteKind('definition', 'Термин', KindGroup.thoughts, fields: [FieldDef('source', 'Источник', FieldType.text)]),
    NoteKind('quote', 'Цитата', KindGroup.thoughts,
        fields: [FieldDef('author', 'Автор', FieldType.text), FieldDef('source', 'Источник', FieldType.text)]),
    NoteKind('draft', 'Черновик', KindGroup.thoughts, hasStatus: true),
    NoteKind('reference', 'Справка', KindGroup.thoughts),
    // people and places
    NoteKind('person', 'Человек', KindGroup.people,
        hasDate: true, repeatable: true, dateLabel: 'День рождения',
        fields: [FieldDef('phone', 'Телефон', FieldType.text), FieldDef('email', 'Почта', FieldType.text), FieldDef('relation', 'Кто это', FieldType.text)]),
    NoteKind('organization', 'Организация', KindGroup.people,
        fields: [FieldDef('site', 'Сайт', FieldType.url), FieldDef('phone', 'Телефон', FieldType.text)]),
    NoteKind('place', 'Место', KindGroup.people, fields: [FieldDef('address', 'Адрес', FieldType.text), _url]),
    NoteKind('conversation', 'Разговор', KindGroup.people, hasDate: true, fields: [_person],
        template: 'О чём говорили:\n\nДоговорились:\n'),
    NoteKind('gift', 'Идея подарка', KindGroup.people, hasStatus: true,
        fields: [FieldDef('for', 'Кому', FieldType.text), FieldDef('price', 'Цена', FieldType.number)]),
    // sources
    NoteKind('link', 'Ссылка', KindGroup.sources, fields: [_url]),
    NoteKind('document', 'Документ', KindGroup.sources, fields: [_url, FieldDef('location', 'Где лежит', FieldType.text)]),
    NoteKind('book', 'Книга', KindGroup.sources, hasStatus: true, diagram: 'rating',
        fields: [FieldDef('author', 'Автор', FieldType.text), _rating, FieldDef('pages', 'Страниц', FieldType.number)]),
    NoteKind('movie', 'Фильм или сериал', KindGroup.sources, hasStatus: true, diagram: 'rating',
        fields: [_rating, FieldDef('year', 'Год', FieldType.number)]),
    NoteKind('course', 'Курс или урок', KindGroup.sources, hasStatus: true,
        fields: [_url, FieldDef('progress', 'Прогресс', FieldType.number, unit: '%')]),
    NoteKind('snippet', 'Фрагмент кода', KindGroup.sources, fields: [FieldDef('language', 'Язык', FieldType.text)]),
    // daily life
    NoteKind('list', 'Список', KindGroup.life, template: '- [ ] \n- [ ] \n- [ ] \n'),
    NoteKind('recipe', 'Рецепт', KindGroup.life,
        fields: [FieldDef('time', 'Время', FieldType.number, unit: 'мин'), FieldDef('servings', 'Порций', FieldType.number)],
        template: 'Ингредиенты:\n\nШаги:\n'),
    NoteKind('access', 'Доступ', KindGroup.life,
        fields: [FieldDef('login', 'Логин', FieldType.text), _url]),
    NoteKind('trip', 'Поездка', KindGroup.life,
        hasDate: true, dateLabel: 'Отправление', fields: [_place, FieldDef('budget', 'Бюджет', FieldType.number)]),
    NoteKind('expense', 'Расход или доход', KindGroup.life,
        hasDate: true, diagram: 'money',
        fields: [
          FieldDef('amount', 'Сумма', FieldType.number),
          FieldDef('direction', 'Что это', FieldType.choice, choices: ['расход', 'доход']),
          FieldDef('category', 'Категория', FieldType.text),
        ]),
    NoteKind('health', 'Здоровье', KindGroup.life, hasDate: true, diagram: 'series',
        fields: [
          FieldDef('metric', 'Что измеряли', FieldType.text),
          FieldDef('value', 'Значение', FieldType.number),
          FieldDef('unit', 'Единица', FieldType.text),
        ]),
    // study
    NoteKind('flashcard', 'Карточка', KindGroup.study, fields: [FieldDef('answer', 'Ответ', FieldType.text)]),
  ];

  static final _byId = {for (final k in all) k.id: k};

  /// Unknown ids fall back to a plain note, so data from newer versions opens.
  static NoteKind byId(String id) => _byId[id] ?? _byId['note']!;

  static bool exists(String id) => _byId.containsKey(id);

  static Iterable<NoteKind> inGroup(KindGroup g) => all.where((k) => k.group == g);
}
