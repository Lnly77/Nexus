class_name GalaxyData
extends RefCounted
## Demo data in the same model as the app: classes with several parents,
## notes with a primary class and extra classes. Also the ring layout.

const CLASSES: Array = [
    {"id": "ev", "name": "События", "p": []},
    {"id": "ac", "name": "Доступы", "p": []},
    {"id": "kn", "name": "Знания", "p": []},
    {"id": "pr", "name": "Проекты", "p": []},
    {"id": "bd", "name": "Дни рождения", "p": ["ev"]},
    {"id": "ic", "name": "Домофоны", "p": ["ac"]},
    {"id": "st", "name": "Учёба", "p": ["kn"]},
    {"id": "sc", "name": "Расписание", "p": ["st", "ev"]},
    {"id": "gh", "name": "GitHub-проекты", "p": ["pr"]},
    {"id": "lc", "name": "Конспекты", "p": ["st"]},
]

const REAL: Array = [
    {"t": "День рождения мамы", "b": "Заказать цветы за неделю.", "c": "bd", "d": "2027-03-12", "k": "", "x": []},
    {"t": "День рождения друга", "b": "Купить подарок и забронировать столик.", "c": "bd", "d": "2026-12-14", "k": "", "x": []},
    {"t": "Код домофона (дом)", "b": "Демо-запись. В приложении такие заметки хранятся зашифрованными.", "c": "ic", "d": "", "k": "подъезд вход дверь калитка", "x": []},
    {"t": "Домофон в общежитии", "b": "Демо-запись.", "c": "ic", "d": "", "k": "подъезд вход", "x": []},
    {"t": "Пары: понедельник", "b": "Python, алгебра, польский.", "c": "sc", "d": "", "k": "", "x": ["ev"]},
    {"t": "Пары: среда", "b": "Базы данных, алгоритмы.", "c": "sc", "d": "", "k": "", "x": ["ev"]},
    {"t": "Конспект: базы данных", "b": "Нормальные формы, индексы, транзакции.", "c": "lc", "d": "", "k": "sql таблицы", "x": []},
    {"t": "Конспект: алгоритмы", "b": "Сложность, сортировки, графы.", "c": "lc", "d": "", "k": "", "x": []},
    {"t": "Список литературы", "b": "Книги к экзамену.", "c": "st", "d": "", "k": "", "x": []},
    {"t": "Second brain", "b": "Это приложение.", "c": "gh", "d": "", "k": "репозиторий код", "x": []},
    {"t": "Парсер расписания", "b": "Скрипт на Python.", "c": "gh", "d": "", "k": "", "x": []},
    {"t": "Идеи для сайта", "b": "Черновик структуры.", "c": "pr", "d": "", "k": "", "x": ["gh"]},
    {"t": "Дедлайн лабораторной", "b": "Сдать отчёт.", "c": "ev", "d": "2026-12-05", "k": "", "x": []},
]


static func omega(r: float) -> float:
    return 1.6 / pow(r, 1.3)


static func class_name_of(id: String) -> String:
    for c in CLASSES:
        if c.id == id:
            return c.name
    return id


static func parents_of(id: String) -> Array:
    for c in CLASSES:
        if c.id == id:
            return c.p
    return []


## One orbit per class. Related classes sit next to each other, root groups are
## separated by a gap where a dust belt goes.
static func layout() -> Dictionary:
    var roots: Array = []
    for c in CLASSES:
        if c.p.is_empty():
            roots.append(c)
    var order: Array = []
    var group := {}
    for gi in roots.size():
        _tree(roots[gi], gi, order, group)
    var rad := {}
    var gaps: Array = []
    var r := 7.0
    var prev := -1
    for c in order:
        if prev >= 0:
            if group[c.id] != prev:
                gaps.append(r + 1.7)
                r += 3.4
            else:
                r += 1.5
        rad[c.id] = r
        prev = group[c.id]
    return {"roots": roots, "order": order, "rad": rad, "gaps": gaps}


static func _tree(c: Dictionary, g: int, order: Array, group: Dictionary) -> void:
    order.append(c)
    group[c.id] = g
    for x in CLASSES:
        if x.p.size() > 0 and x.p[0] == c.id:
            _tree(x, g, order, group)


## The real notes plus deterministic filler so the galaxy looks populated.
static func make_notes() -> Array:
    var notes: Array = REAL.duplicate(true)
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    var words := ["Идея", "План", "Заметка", "Ссылка", "Черновик", "Итоги", "Вопрос", "Контакт", "Памятка"]
    var wt := [3, 2, 4, 2, 3, 2, 5, 2, 3, 4]
    var sum := 0
    for w in wt:
        sum += w
    for i in 270:
        var r := rng.randf() * sum
        var k := 0
        while k < wt.size() - 1 and r > wt[k]:
            r -= wt[k]
            k += 1
        notes.append({
            "t": "%s · %s %d" % [words[i % 9], CLASSES[k].name.to_lower(), i + 1],
            "b": "Демо-заметка.", "c": CLASSES[k].id, "d": "", "k": "", "x": [],
        })
    return notes


## The class and everything below it.
static func subtree(id: String) -> Dictionary:
    var s := {id: true}
    var changed := true
    while changed:
        changed = false
        for c in CLASSES:
            if not s.has(c.id):
                for p in c.p:
                    if s.has(p):
                        s[c.id] = true
                        changed = true
                        break
    return s


## The class and all classes above it.
static func ancestors(id: String) -> Dictionary:
    var s := {id: true}
    var queue := [id]
    while not queue.is_empty():
        for p in parents_of(queue.pop_back()):
            if not s.has(p):
                s[p] = true
                queue.append(p)
    return s
