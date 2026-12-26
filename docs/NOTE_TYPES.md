# Note types and diagrams

[English](NOTE_TYPES.md) · [Русский](NOTE_TYPES.ru.md)

Every note has a **type** (the "mark"). The type decides the extra fields, whether the note has a date or a status, the starting text and which diagrams fit a collection of such notes. The catalog is in `lib/domain/note_kinds.dart`; adding a type is one entry there plus an icon in `lib/ui/note_kind_icons.dart`.

| Group | Types |
| --- | --- |
| Time and tasks | event, task, meeting, habit, goal, project, schedule, journal |
| Thoughts | note, idea, question, decision, term, quote, draft, reference |
| People and places | person, organization, place, conversation, gift idea |
| Sources | link, document, book, movie, course, code snippet |
| Daily life | list, recipe, access, trip, expense or income, health |
| Study | flashcard |

A class can set the default type for its notes ("Classes" screen, menu of a class).

## Status and what happens to finished things

Types with a status (task, goal, project, idea, question, draft, gift idea, book, movie, course) go through: open, in progress, waiting, done, cancelled. "Done" is one tap (on the map card, in the class list, on the "Soon" screen, in the notification). A repeating note, or a habit, is not closed: this occurrence is recorded and the date moves to the next one. Done items dim on the map and move to the archive after 7 days; one-off events, meetings, conversations and trips move after 30 days. Nothing is deleted: see "Done and archive" in the map menu.

## Smart add

The "+" button on the map opens a one-line quick capture. Type a thought and the system picks the type, the class and the date from the words:

- `позвонить маме завтра в 9` → task, tomorrow 09:00
- `в пятницу в 18:30 встреча с командой` → meeting
- `день рождения Марека 12 марта` → event, every year
- `купил хлеб за 120 руб` → expense
- `#дом купить молоко` → class "Дом" is chosen by the tag; `@Марек` names a person

The class comes from the words of the notes you already have. If nothing fits, the note goes to "Входящие" (Inbox). All of it is rules and statistics on your device, there is no model and no network.

## Smart search

The search bar understands plain phrases and shows how it read them:

- `задачи на этой неделе` ("tasks this week") → type task and the week
- `что я записал про домофон в прошлом месяце` ("what I wrote about the intercom last month") → the word and last month
- `просроченные задачи` (overdue), `невыполненные задачи` (not done), `выполненное` (done)
- `дни рождения в марте` ("birthdays in March") → notes with a date in March (repeating ones too)
- operators: `тип:расход`, `класс:Дом`, `статус:открыто`, `до:2026-12-31`, `после:01.12`, `с:Марек`
- quotes switch parsing off: `"задачи на неделе"` is searched as text

If a phrase looks like a type but finds nothing, it is searched as plain text. Words are matched with their forms and typos.

## Diagrams

Open a class (class card on the map, or "List and diagrams" in the class menu). A switch at the top flips between the list and the diagrams. What is drawn depends on the types in the class:

| Types | Diagrams |
| --- | --- |
| task, goal, project | statuses (ring), done per week |
| habit | calendar by day, streak of days in a row |
| expense | spending per month, spending by category this month |
| health, journal | a line of values per metric, mood over time |
| book, movie | distribution of ratings |
| any class | split by subclass and by type, new notes per week |
