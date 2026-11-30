extends Node3D
## Galaxy view: one orbit ring per class, notes as glowing beads on the rings.
## Orbital motion runs in the bead shader. The CPU recomputes positions only for
## picking, camera focus and labels, using the same formula as the shader.

const BEAD := preload("res://shaders/bead.gdshader")
const D := preload("res://scripts/galaxy_data.gd")
const NOTE_LABELS := 13  # notes with a text label (the real ones)

var notes: Array
var lay: Dictionary
var words: Array = []
var N := 0
var nr := PackedFloat32Array()
var na := PackedFloat32Array()
var nw := PackedFloat32Array()
var ny := PackedFloat32Array()
var nb := PackedFloat32Array()
var hs := PackedFloat32Array()
var ht := PackedFloat32Array()
var ccr := PackedFloat32Array()
var cca := PackedFloat32Array()
var ccw := PackedFloat32Array()
var cidx := {}
var mats: Array = []
var notes_mm: MultiMesh
var class_mm: MultiMesh
var hit_mm: MultiMesh
var sel_mm: MultiMesh
var pulse_mat: ShaderMaterial
var hit_mat: ShaderMaterial
var sel_mat: ShaderMaterial
var urgent: Array = []
var hits: Array = []
var class_hit := {}
var search_on := false
var dirty := false
var t := 0.0
var rng := RandomNumberGenerator.new()
var tok_re: RegEx

var cam: Camera3D
var th := 0.5
var ph := 1.26
var rad := 140.0
var goal_rad := 56.0
var vth := 0.0
var vph := 0.0
var tgt := Vector3.ZERO
var fk := ""  # focus kind: "", "core", "c" (class), "n" (note)
var fi := -1

var touches := {}
var pinch_prev := 0.0
var mouse_down := false
var moved := 0.0
var down_ms := 0

var labels: Array = []
var ui_q: LineEdit
var ui_res: HFlowContainer
var ui_fps: Label
var ui_panel: PanelContainer
var ui_title: Label
var ui_body: Label
var ui_chips: HFlowContainer


func _ready() -> void:
    lay = D.layout()
    notes = D.make_notes()
    tok_re = RegEx.create_from_string("[^\\p{L}\\p{N}]+")
    rng.seed = 11
    _env()
    _stars()
    _haze()
    _belts()
    _rings()
    _beads()
    _classes()
    _core()
    cam = Camera3D.new()
    cam.fov = 50.0
    cam.far = 2000.0
    add_child(cam)
    _ui()
    for i in N:
        var n: Dictionary = notes[i]
        var parts: Array = [n.t, n.b, n.k, D.class_name_of(n.c)]
        for x in n.x:
            parts.append(D.class_name_of(x))
        words.append(_tokens(" ".join(parts)))


# ------------------------------------------------------------------ building

func _env() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("1c1e22")
    env.glow_enabled = true
    env.glow_intensity = 0.8
    env.glow_bloom = 0.15
    env.glow_hdr_threshold = 0.8
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)


## A MultiMesh of beads with its own material. Properties must be set before instance_count.
func _make_mm(count: int, size: float, bright: float) -> Dictionary:
    var quad := QuadMesh.new()
    quad.size = Vector2.ONE
    var mat := ShaderMaterial.new()
    mat.shader = BEAD
    mat.set_shader_parameter("u_size", size)
    mat.set_shader_parameter("u_bright", bright)
    quad.material = mat
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.use_colors = true
    mm.use_custom_data = true
    mm.mesh = quad
    mm.instance_count = count
    var mmi := MultiMeshInstance3D.new()
    mmi.multimesh = mm
    mmi.custom_aabb = AABB(Vector3(-600, -600, -600), Vector3(1200, 1200, 1200))
    add_child(mmi)
    mats.append(mat)
    return {"mm": mm, "mat": mat}


func _set_bead(mm: MultiMesh, slot: int, r: float, a: float, w: float, y: float, col: Color) -> void:
    mm.set_instance_transform(slot, Transform3D.IDENTITY)
    mm.set_instance_color(slot, col)
    mm.set_instance_custom_data(slot, Color(r, a, w, y))


func _bind(mm: MultiMesh, slot: int, i: int, col: Color) -> void:
    _set_bead(mm, slot, nr[i], na[i], nw[i], ny[i], col)


func _stars() -> void:
    var m := _make_mm(1800, 1.6, 1.0)
    for i in 1800:
        var b := rng.randf_range(0.2, 0.7)
        _set_bead(m.mm, i, rng.randf_range(300, 450), rng.randf() * TAU, 0.0, rng.randf_range(-350, 350), Color(b, b, b, 1))


func _haze() -> void:
    var m := _make_mm(8, 130.0, 1.0)
    for i in 8:
        _set_bead(m.mm, i, rng.randf_range(0, 70), rng.randf() * TAU, 0.0, rng.randfn(0, 12), Color(1, 1, 1, 0.045))


func _belts() -> void:
    var gaps: Array = lay.gaps
    for gi in gaps.size():
        var m := _make_mm(3200, 0.17, 1.0)
        for i in 3200:
            var b := rng.randf_range(0.12, 0.5)
            _set_bead(m.mm, i, float(gaps[gi]) + rng.randfn(0, 0.9), rng.randf() * TAU, 0.012 - gi * 0.003, rng.randfn(0, 0.35), Color(b, b, b, 1))


func _rings() -> void:
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = Color(0.55, 0.57, 0.62, 0.3)
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    for c in lay.order:
        var r: float = lay.rad[c.id]
        var pts := PackedVector3Array()
        for i in 129:
            var a := TAU * i / 128.0
            pts.append(Vector3(cos(a) * r, 0, sin(a) * r))
        var arr := []
        arr.resize(Mesh.ARRAY_MAX)
        arr[Mesh.ARRAY_VERTEX] = pts
        var mesh := ArrayMesh.new()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arr)
        var mi := MeshInstance3D.new()
        mi.mesh = mesh
        mi.material_override = mat
        add_child(mi)


func _beads() -> void:
    N = notes.size()
    for arr in [nr, na, nw, ny, nb, hs, ht]:
        arr.resize(N)
    var real := D.REAL.size()
    for i in N:
        var base: float = lay.rad[notes[i].c]
        nr[i] = base + (rng.randfn(0, 0.45) if i >= real else 0.0)
        na[i] = rng.randf() * TAU
        nw[i] = D.omega(base)
        ny[i] = rng.randfn(0, 0.25)
        nb[i] = 0.95 if i < real else rng.randf_range(0.3, 0.8)
        hs[i] = 1.0
        ht[i] = 1.0
        if _days_left(i) >= 0 and _days_left(i) <= 14:
            urgent.append(i)
    var m := _make_mm(N, 0.5, 1.0)
    notes_mm = m.mm
    for i in N:
        _bind(notes_mm, i, i, Color(nb[i], nb[i], nb[i] * 1.05, 1))
    var p := _make_mm(maxi(urgent.size(), 1), 2.0, 1.0)
    pulse_mat = p.mat
    for j in urgent.size():
        _bind(p.mm, j, urgent[j], Color(1, 1, 1, 0.5))
    var h := _make_mm(12, 2.4, 1.0)
    hit_mm = h.mm
    hit_mat = h.mat
    var s := _make_mm(1, 3.2, 1.0)
    sel_mm = s.mm
    sel_mat = s.mat
    _clear_marks()


func _clear_marks() -> void:
    for j in 12:
        _set_bead(hit_mm, j, 0, 0, 0, 0, Color(0, 0, 0, 0))
    _set_bead(sel_mm, 0, 0, 0, 0, 0, Color(0, 0, 0, 0))


func _classes() -> void:
    var cl: Array = D.CLASSES
    ccr.resize(cl.size())
    cca.resize(cl.size())
    ccw.resize(cl.size())
    var m := _make_mm(cl.size(), 2.4, 1.3)
    class_mm = m.mm
    for k in cl.size():
        cidx[cl[k].id] = k
        ccr[k] = lay.rad[cl[k].id]
        cca[k] = rng.randf() * TAU
        ccw[k] = D.omega(ccr[k])
        _set_bead(class_mm, k, ccr[k], cca[k], ccw[k], 0, Color.WHITE)


func _core() -> void:
    var m := _make_mm(1, 7.0, 0.5)
    _set_bead(m.mm, 0, 0, 0, 0, 0, Color(1, 1, 1, 1))
    var mesh := SphereMesh.new()
    mesh.radius = 0.6
    mesh.height = 1.2
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = Color(0.9, 0.92, 0.96)
    var mi := MeshInstance3D.new()
    mi.mesh = mesh
    mi.material_override = mat
    add_child(mi)


# ------------------------------------------------------------------------ UI

func _label(text: String, kind: String, idx: int, col: Color, parent: Control) -> void:
    var l := Label.new()
    l.text = text
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    l.add_theme_font_size_override("font_size", 11)
    l.add_theme_color_override("font_color", col)
    l.add_theme_color_override("font_outline_color", Color.BLACK)
    l.add_theme_constant_override("outline_size", 4)
    parent.add_child(l)
    labels.append({"node": l, "kind": kind, "idx": idx})


func _ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var root := Control.new()
    root.set_anchors_preset(Control.PRESET_FULL_RECT)
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(root)

    _label("ЯДРО\n%d ЗАМЕТОК · %d ОРБИТ" % [N, D.CLASSES.size()], "core", 0, Color(0.83, 0.85, 0.88), root)
    for k in D.CLASSES.size():
        _label(String(D.CLASSES[k].name).to_upper(), "c", k, Color(0.83, 0.85, 0.88), root)
    for i in NOTE_LABELS:
        _label(String(notes[i].t), "n", i, Color(0.67, 0.69, 0.74), root)

    var top := MarginContainer.new()
    top.set_anchors_preset(Control.PRESET_TOP_WIDE)
    top.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var safe_top := 12 + int(DisplayServer.get_display_safe_area().position.y)
    top.add_theme_constant_override("margin_top", safe_top)
    top.add_theme_constant_override("margin_left", 12)
    top.add_theme_constant_override("margin_right", 12)
    root.add_child(top)
    var box := VBoxContainer.new()
    box.mouse_filter = Control.MOUSE_FILTER_IGNORE
    top.add_child(box)
    var bar := HBoxContainer.new()
    bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
    box.add_child(bar)
    ui_q = LineEdit.new()
    ui_q.placeholder_text = "Поиск: слово или его начало"
    ui_q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    ui_q.text_changed.connect(_search)
    ui_q.text_submitted.connect(func(_s: String) -> void:
        if hits.size() > 0:
            _go("n:%d" % hits[0])
        ui_q.release_focus())
    bar.add_child(ui_q)
    var home := Button.new()
    home.text = "Ядро"
    home.pressed.connect(func() -> void: _focus("", -1))
    bar.add_child(home)
    ui_res = HFlowContainer.new()
    ui_res.mouse_filter = Control.MOUSE_FILTER_IGNORE
    box.add_child(ui_res)
    ui_fps = Label.new()
    ui_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    ui_fps.add_theme_font_size_override("font_size", 11)
    ui_fps.modulate = Color(1, 1, 1, 0.5)
    ui_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
    box.add_child(ui_fps)

    ui_panel = PanelContainer.new()
    ui_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    ui_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
    ui_panel.visible = false
    root.add_child(ui_panel)
    var pm := MarginContainer.new()
    for side in ["left", "right", "top", "bottom"]:
        pm.add_theme_constant_override("margin_" + side, 14)
    ui_panel.add_child(pm)
    var pv := VBoxContainer.new()
    pm.add_child(pv)
    ui_title = Label.new()
    ui_title.add_theme_font_size_override("font_size", 18)
    pv.add_child(ui_title)
    ui_body = Label.new()
    ui_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    ui_body.custom_minimum_size = Vector2(280, 0)
    ui_body.modulate = Color(1, 1, 1, 0.65)
    pv.add_child(ui_body)
    ui_chips = HFlowContainer.new()
    pv.add_child(ui_chips)


func _chip(parent: Control, text: String, key: String) -> void:
    var b := Button.new()
    b.text = text
    b.add_theme_font_size_override("font_size", 12)
    b.pressed.connect(_go.bind(key))
    parent.add_child(b)


func _clear(node: Node) -> void:
    for c in node.get_children():
        c.queue_free()


func _fill_panel() -> void:
    if fk == "":
        ui_panel.visible = false
        return
    _clear(ui_chips)
    if fk == "core":
        ui_title.text = "Ядро"
        ui_body.text = "%d орбит, %d заметок. Коснись бусины или орбиты, чтобы подлететь." % [D.CLASSES.size(), N]
        for c in lay.roots:
            _chip(ui_chips, c.name, "c:" + c.id)
    elif fk == "n":
        var n: Dictionary = notes[fi]
        ui_title.text = n.t
        var d := _days_left(fi)
        var when := ""
        if n.d != "":
            when = ("Дата прошла" if d < 0 else "Сегодня" if d == 0 else "Через %d дн." % d) + " · " + n.d + "\n"
        ui_body.text = when + n.b
        _chip(ui_chips, D.class_name_of(n.c), "c:" + n.c)
        for x in n.x:
            _chip(ui_chips, "также: " + D.class_name_of(x), "c:" + x)
    else:
        var c: Dictionary = D.CLASSES[fi]
        var sub := D.subtree(c.id)
        var inside: Array = []
        for i in N:
            if sub.has(notes[i].c):
                inside.append(i)
        var parents := ", ".join(c.p.map(D.class_name_of)) if c.p.size() > 0 else "корневой класс"
        ui_title.text = c.name
        ui_body.text = "Входит в: %s · заметок: %d" % [parents, inside.size()]
        for p in c.p:
            _chip(ui_chips, "↑ " + D.class_name_of(p), "c:" + p)
        for x in D.CLASSES:
            if x.p.size() > 0 and x.p[0] == c.id:
                _chip(ui_chips, x.name, "c:" + x.id)
        var shown := 0
        for i in inside:
            if i < NOTE_LABELS and notes[i].c == c.id and shown < 10:
                _chip(ui_chips, notes[i].t, "n:%d" % i)
                shown += 1
    ui_panel.visible = true
    ui_panel.reset_size.call_deferred()


# ------------------------------------------------------------------- focus

func _go(key: String) -> void:
    if key == "core":
        _focus("core", 0)
    elif key.begins_with("c:"):
        _focus("c", cidx[key.substr(2)])
    else:
        _focus("n", int(key.substr(2)))


func _focus(kind: String, idx: int) -> void:
    fk = kind
    fi = idx
    goal_rad = {"": 56.0, "core": 56.0, "c": 15.0, "n": 4.5}[kind]
    if kind == "n":
        _bind(sel_mm, 0, idx, Color(1, 1, 1, 0.9))
    else:
        _set_bead(sel_mm, 0, 0, 0, 0, 0, Color(0, 0, 0, 0))
    _fill_panel()


func _note_pos(i: int) -> Vector3:
    var a := na[i] + t * nw[i]
    return Vector3(cos(a) * nr[i], ny[i], sin(a) * nr[i])


func _class_pos(k: int) -> Vector3:
    var a := cca[k] + t * ccw[k]
    return Vector3(cos(a) * ccr[k], 0, sin(a) * ccr[k])


func _focus_pos() -> Vector3:
    if fk == "n":
        return _note_pos(fi)
    if fk == "c":
        return _class_pos(fi)
    return Vector3.ZERO


func _days_left(i: int) -> int:
    var d: String = notes[i].d
    if d == "":
        return -999
    return int(ceil((Time.get_unix_time_from_datetime_string(d + "T00:00:00") - Time.get_unix_time_from_system()) / 86400.0))


# ------------------------------------------------------------------- search

func _tokens(s: String) -> PackedStringArray:
    var plain := TextServerManager.get_primary_interface().strip_diacritics(s.to_lower()).replace("ł", "l")
    return tok_re.sub(plain, " ", true).split(" ", false)


## Every token must be a prefix of some word (title, text, hidden keywords, class names).
func _search(_text: String = "") -> void:
    var tk := _tokens(ui_q.text)
    search_on = tk.size() > 0
    hits.clear()
    class_hit.clear()
    var hit_set := {}
    if search_on:
        for i in N:
            var ok := true
            for x in tk:
                var found := false
                for w in words[i]:
                    if w.begins_with(x):
                        found = true
                        break
                if not found:
                    ok = false
                    break
            if ok:
                hits.append(i)
                hit_set[i] = true
                for c in [notes[i].c] + notes[i].x:
                    for a in D.ancestors(c):
                        class_hit[a] = true
    for i in N:
        ht[i] = 1.0 if (not search_on or hit_set.has(i)) else 0.06
    dirty = true
    _clear_marks()
    if _is_marking():
        for j in mini(hits.size(), 12):
            _bind(hit_mm, j, hits[j], Color(1, 1, 1, 0.8))
    for k in D.CLASSES.size():
        var dim := not search_on or class_hit.has(D.CLASSES[k].id)
        class_mm.set_instance_color(k, Color(1, 1, 1, 1.0 if dim else 0.3))
    _clear(ui_res)
    if search_on:
        if hits.is_empty():
            var b := Button.new()
            b.text = "Ничего не найдено"
            b.disabled = true
            ui_res.add_child(b)
        for j in mini(hits.size(), 6):
            _chip(ui_res, notes[hits[j]].t, "n:%d" % hits[j])
    if fk == "n":
        _bind(sel_mm, 0, fi, Color(1, 1, 1, 0.9))


func _is_marking() -> bool:
    return search_on and hits.size() < N


# -------------------------------------------------------------------- input

func _unhandled_input(e: InputEvent) -> void:
    if e is InputEventScreenTouch:
        if e.pressed:
            if touches.is_empty():
                moved = 0.0
                down_ms = Time.get_ticks_msec()
            touches[e.index] = e.position
        else:
            var was_single := touches.size() == 1
            touches.erase(e.index)
            if was_single and moved < 8.0 and Time.get_ticks_msec() - down_ms < 450:
                _pick(e.position)
        pinch_prev = 0.0
        vth = 0.0
        vph = 0.0
    elif e is InputEventScreenDrag:
        touches[e.index] = e.position
        moved += e.relative.length()
        if touches.size() >= 2:
            var ks := touches.keys()
            var d: float = touches[ks[0]].distance_to(touches[ks[1]])
            if pinch_prev > 0.0:
                goal_rad = clampf(goal_rad * pinch_prev / d, 3.0, 130.0)
            pinch_prev = d
        else:
            _rotate(e.relative)
    elif e is InputEventMouseButton:
        if e.button_index == MOUSE_BUTTON_LEFT:
            mouse_down = e.pressed
            if e.pressed:
                moved = 0.0
                down_ms = Time.get_ticks_msec()
                vth = 0.0
                vph = 0.0
            elif moved < 8.0 and Time.get_ticks_msec() - down_ms < 450:
                _pick(e.position)
        elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
            goal_rad = clampf(goal_rad * 0.92, 3.0, 130.0)
        elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            goal_rad = clampf(goal_rad / 0.92, 3.0, 130.0)
    elif e is InputEventMouseMotion and mouse_down:
        moved += e.relative.length()
        _rotate(e.relative)


func _rotate(rel: Vector2) -> void:
    var dt := maxf(get_process_delta_time(), 0.008)
    th -= rel.x * 0.006
    ph = clampf(ph - rel.y * 0.006, 0.15, 2.99)
    vth = clampf(-rel.x * 0.006 / dt, -6.0, 6.0)
    vph = clampf(-rel.y * 0.006 / dt, -6.0, 6.0)


## The candidate closest to the tap ray wins, each kind has its own tolerance.
func _pick(pos: Vector2) -> void:
    var o := cam.project_ray_origin(pos)
    var d := cam.project_ray_normal(pos)
    var tol := maxf(0.3, rad * 0.011)
    var best_kind := ""
    var best_idx := -1
    var best_score := 1.0
    var cands: Array = [["core", 0, Vector3.ZERO, 2.5]]
    for k in D.CLASSES.size():
        cands.append(["c", k, _class_pos(k), tol * 2.0])
    for i in N:
        cands.append(["n", i, _note_pos(i), tol])
    for c in cands:
        var v: Vector3 = c[2] - o
        var along := v.dot(d)
        if along <= 0.0:
            continue
        var score := (v - d * along).length() / float(c[3])
        if score < best_score:
            best_score = score
            best_kind = c[0]
            best_idx = c[1]
    _focus(best_kind, best_idx)


# -------------------------------------------------------------------- frame

func _process(dt: float) -> void:
    t += dt
    for m in mats:
        m.set_shader_parameter("u_time", t)
    var s := 2.0 + 0.5 * sin(t * 4.0)
    hit_mat.set_shader_parameter("u_size", s)
    sel_mat.set_shader_parameter("u_size", 3.2 + 0.4 * sin(t * 4.0))
    pulse_mat.set_shader_parameter("u_size", 1.8 + 0.7 * sin(t * 3.2))

    if dirty:
        var k := 1.0 - exp(-dt * 8.0)
        var moving := false
        for i in N:
            hs[i] += (ht[i] - hs[i]) * k
            if absf(ht[i] - hs[i]) > 0.002:
                moving = true
            var f := nb[i] * hs[i]
            notes_mm.set_instance_color(i, Color(f, f, f * 1.05, 1))
        dirty = moving

    if touches.is_empty() and not mouse_down:
        th += vth * dt
        ph = clampf(ph + vph * dt, 0.15, 2.99)
        var damp := exp(-dt * 3.5)
        vth *= damp
        vph *= damp
        if fk == "" and absf(vth) < 0.02:
            th += dt * 0.025
    rad += (goal_rad - rad) * (1.0 - exp(-dt * 4.0))
    tgt = tgt.lerp(_focus_pos(), 1.0 - exp(-dt * 5.0))
    var sp := sin(ph)
    cam.position = tgt + Vector3(rad * sp * sin(th), rad * cos(ph), rad * sp * cos(th))
    cam.look_at(tgt, Vector3.UP)
    _update_labels()
    ui_fps.text = "%d fps" % Engine.get_frames_per_second()


func _update_labels() -> void:
    for l in labels:
        var node: Label = l.node
        var p := Vector3.ZERO
        var a := 0.0
        match l.kind:
            "c":
                p = _class_pos(l.idx)
                a = 1.0 if (not search_on or class_hit.has(D.CLASSES[l.idx].id)) else 0.3
            "n":
                p = _note_pos(l.idx)
                var near := tgt.distance_to(p)
                var sel := fk == "n" and fi == l.idx
                if sel:
                    a = 1.0
                elif search_on and hits.size() < 8 and hits.has(l.idx):
                    a = 1.0
                elif rad < 18.0 and near < 8.0:
                    a = 1.0 - near / 8.0
            _:
                a = 1.0
        if cam.is_position_behind(p):
            a = 0.0
        node.modulate.a = a
        if a > 0.0:
            var sc := cam.unproject_position(p)
            node.position = sc + (Vector2(-node.size.x * 0.5, 12) if l.kind == "core" else Vector2(8, -8))
