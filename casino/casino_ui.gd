extends CanvasLayer

const SafeArea := preload("res://ui_safe_area.gd")
## CASINO NEON PEARL — panels, seating and game controllers.
## All rules live in the pure logic classes (casino/*_logic.gd);
## this file is presentation + flow only. Economy: main.money is
## cash, main.chips is the chip balance; NEON CIRCLE points derive
## from main.casino_stats.total_bet (100 bet = 1 pt).

const BJL := preload("res://casino/blackjack_logic.gd")
const ROL := preload("res://casino/roulette_logic.gd")
const PKL := preload("res://casino/poker_logic.gd")

const GOLD := Color(0.85, 0.65, 0.25)
const PINK := Color(1.0, 0.45, 0.75)

var _main: Node = null
var _player: Node3D = null
var _font: Font = null
var _site: Dictionary = {}
var _cz: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _card_atlas: Texture2D = null
var _card_back: Texture2D = null

var _root: CenterContainer = null
var _banner: Label = null
var _banner_t: float = 0.0

# seating
var _seated: Dictionary = {}
var _table_view: Node3D
var _bj_deal_lock := 0.0
var _table_model_was_visible := true
var _seat_back: Vector3 = Vector3.ZERO

# patrol / ambience state
var _patrol_state: Array = []   # {node, points, seg, pos}
var _vip_warned_cd: float = 0.0

# cage
var _cage_amount: int = 1000
var _cage_vip: bool = false

# blackjack
var _bj_shoe: RefCounted = null
var _bj: RefCounted = null
var _bj_bet: int = 0
var _bj_reveal: Array = []      # pending dealer-card reveal steps
var _bj_reveal_t: float = 0.0
var _bj_settled: bool = true
var _bj_reveal_balance := 0

# roulette
var _roul_bets: Array = []
var _roul_last: Array = []
var _roul_denom: int = 100
var _roul_mode: String = "straight"
var _roul_first: int = -1
var _spin: Dictionary = {}
var _ball: MeshInstance3D = null
var _dolly: MeshInstance3D = null
const Wheel := preload("res://casino/roulette_wheel.gd")
var _roulette_result_hold := 0.0
var _roulette_landed_pocket := -1
var _wheel_rattle: AudioStreamPlayer

# poker
var _pk: RefCounted = null
var _pk_wait: float = 0.0
var _pk_phase: String = ""      # "" | "play" | "showdown" | "rebuy"
var _pk_show_t: float = 0.0

# slot
var _slot_reels: Array = []

func setup(m: Node, font: Font) -> void:
	_main = m
	_font = font
	_player = m.get("player")
	_rng.randomize()
	var city: Node = m.get("city")
	if city != null:
		for s in city.get("shop_sites"):
			if String(s.get("kind", "")) == "casino":
				_site = s
				_cz = s["casino"]
				break
	_card_atlas = TextureLoader.load_tex(
		"res://assets/textures/card_atlas.jpg", "res://assets/texture_data/card_atlas.tres")
	_card_back = TextureLoader.load_tex(
		"res://assets/textures/neon_pearl_card_back.jpg", "res://assets/texture_data/neon_pearl_card_back.tres")
	_root = CenterContainer.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	get_viewport().size_changed.connect(_layout_safe_ui)
	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_override("font", _font)
	_banner.add_theme_font_size_override("font_size", 40)
	_banner.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_banner.position = Vector2(-400, 90)
	_banner.size = Vector2(800, 60)
	_banner.visible = false
	add_child(_banner)
	_wheel_rattle = AudioStreamPlayer.new()
	_wheel_rattle.stream = _make_wheel_click()
	_wheel_rattle.volume_db = -13
	_wheel_rattle.max_polyphony = 3
	add_child(_wheel_rattle)
	# roulette ball + dolly live in the 3D world
	var sm := SphereMesh.new()
	sm.radius = Wheel.BALL_RADIUS
	sm.height = Wheel.BALL_RADIUS * 2.0
	_ball = MeshInstance3D.new()
	_ball.mesh = sm
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.95, 0.95, 0.98)
	bm.metallic = 0.15
	bm.emission_enabled = true
	bm.emission = Color(0.18, 0.19, 0.22)
	bm.roughness = 0.25
	_ball.material_override = bm
	_ball.visible = false
	_main.add_child(_ball)
	for pd in _cz.get("patrols", []):
		_patrol_state.append({"node": pd["node"], "points": pd["points"],
			"speed": float(pd["speed"]), "seg": 0})
		People.play(People.find_ap(pd["node"]), "Walk")

# --- economy helpers ---------------------------------------------------

func _chips() -> int:
	return int(_main.get("chips"))

func _money() -> int:
	return int(_main.get("money"))

func _points() -> int:
	return int(_main.get("casino_stats")["total_bet"]) / 100

func _rank() -> String:
	var p: int = _points()
	if p >= 10000:
		return "GOLD"
	if p >= 1000:
		return "SILVER"
	return "MEMBER"

func _is_gold() -> bool:
	return _points() >= 10000

func _track_bet(amount: int) -> void:
	var st: Dictionary = _main.get("casino_stats")
	st["total_bet"] = int(st["total_bet"]) + amount

func _track_return(amount: int) -> void:
	var st: Dictionary = _main.get("casino_stats")
	st["total_returned"] = int(st["total_returned"]) + amount

func _toast(msg: String) -> void:
	_main.get("hud").call("toast", msg)

func _show_banner(msg: String, secs: float = 3.0) -> void:
	_banner.text = msg
	_banner.visible = true
	_banner_t = secs

# --- generic panel scaffolding -----------------------------------------

func _close_panel() -> void:
	if _root != null:
		for c in _root.get_children():
			_root.remove_child(c)
			c.queue_free()
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE

var _sb_cache: Dictionary = {}

func _panel_style(w: int, h: int) -> StyleBoxTexture:
	var key: String = "panel|%d|%d" % [w, h]
	if not _sb_cache.has(key):
		_sb_cache[key] = CpUi.style(Vector2i(w, h), CpUi.INK_SOLID, GOLD, 16.0, 3.0)
	return _sb_cache[key]

var _safe_ui_rect := Rect2()
var _bottom_panel_height := 0.0
var _bj_safe_hud: Control

func _layout_safe_ui() -> void:
	var full := get_viewport().get_visible_rect()
	_safe_ui_rect = SafeArea.visible_rect(get_viewport())
	_root.anchor_top = 1.0 if _bottom_panel_height > 0.0 else 0.0
	SafeArea.fit(_root, _safe_ui_rect, full)
	if _bottom_panel_height > 0.0:
		var height := minf(_bottom_panel_height, _safe_ui_rect.size.y * 0.53)
		_root.offset_bottom -= 8.0
		_root.offset_top = _root.offset_bottom - height
	if is_instance_valid(_bj_safe_hud):
		_bj_safe_hud.custom_minimum_size = _safe_ui_rect.size
	if OS.has_feature("ios") and is_instance_valid(_banner):
		_banner.position = Vector2(_safe_ui_rect.get_center().x - 400.0, _safe_ui_rect.position.y + 90.0)

func _fit_scroll_panel(pc: PanelContainer, min_size: Vector2) -> void:
	pc.custom_minimum_size = Vector2(min_size.x, minf(min_size.y, maxf(1.0, SafeArea.visible_rect(get_viewport()).size.y - 32.0)))

func _open_panel(title: String, min_size: Vector2, scrollable: bool = false) -> VBoxContainer:
	_close_panel()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_bottom_panel_height = min_size.y if is_instance_valid(_table_view) else 0.0
	_layout_safe_ui()
	if _bottom_panel_height > 0.0:
		min_size.y = minf(min_size.y, _safe_ui_rect.size.y * 0.53)
	var pc := PanelContainer.new()
	pc.custom_minimum_size = min_size
	pc.add_theme_stylebox_override("panel", _panel_style(int(min_size.x), int(min_size.y)))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	if scrollable:
		var outer := VBoxContainer.new()
		pc.add_child(outer)
		var scroll := ScrollContainer.new()
		scroll.name = "BetScroll"
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		outer.add_child(scroll)
		scroll.add_child(vb)
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.set_meta("actions_parent", outer)
		_fit_scroll_panel(pc, min_size)
		var fit := func() -> void: _fit_scroll_panel(pc, min_size)
		get_viewport().size_changed.connect(fit)
		pc.tree_exiting.connect(func() -> void:
			if get_viewport().size_changed.is_connected(fit):
				get_viewport().size_changed.disconnect(fit))
	else:
		pc.add_child(vb)
	var head := HBoxContainer.new()
	var tl := _mk_label(title, 30, GOLD)
	head.add_child(tl)
	var spacer := Control.new()
	head.add_child(spacer)
	var bal := _mk_label("チップ %d" % _chips(), 22, CpUi.ICY)
	bal.name = "BalLabel"
	head.add_child(bal)
	vb.add_child(head)
	_root.add_child(pc)
	return vb

func _refresh_bal(vb: Node) -> void:
	var bal: Label = vb.get_parent().find_child("BalLabel", true, false) as Label
	if bal != null:
		bal.text = "チップ %d" % _chips()

func _mk_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# a wrapping CJK label reports a ~1-char minimum width, so inside an
	# HBox it collapses into a vertical strip; expanding fixes the row
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _mk_button(text: String, rim: Color, min_w: float = 120.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 56)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", CpUi.ICY)
	b.add_theme_color_override("font_pressed_color", Color(0.02, 0.03, 0.04))
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.5, 0.55))
	var w: int = maxi(120, int(min_w))
	var key: String = "btn|%d|%s" % [w, str(rim)]
	if not _sb_cache.has(key):
		_sb_cache[key] = {
			"normal": CpUi.style(Vector2i(w, 56), CpUi.INK, rim, 10.0, 2.5),
			"hover": CpUi.style(Vector2i(w, 56), Color(0.05, 0.08, 0.1, 0.95), rim, 10.0, 3.0),
			"pressed": CpUi.style(Vector2i(w, 56), rim, rim, 10.0, 2.5),
			"disabled": CpUi.style(Vector2i(w, 56), Color(0.02, 0.03, 0.04, 0.6), Color(0.3, 0.32, 0.35, 0.7), 10.0, 2.0),
		}
	var st: Dictionary = _sb_cache[key]
	b.add_theme_stylebox_override("normal", st["normal"])
	b.add_theme_stylebox_override("hover", st["hover"])
	b.add_theme_stylebox_override("pressed", st["pressed"])
	b.add_theme_stylebox_override("disabled", st["disabled"])
	return b

func _card_rect(card: int, back: bool, w: float = 62.0) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(w, w * (88.0 / 63.0))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	if back and _card_back != null:
		tr.texture = _card_back
	elif _card_atlas != null:
		var at := AtlasTexture.new()
		at.atlas = _card_atlas
		var sz: Vector2 = _card_atlas.get_size()
		var cw: float = sz.x / 13.0
		var ch: float = sz.y / 5.0
		if back:
			at.region = Rect2(0, 4.0 * ch, cw, ch)
		else:
			at.region = Rect2(float(card % 13) * cw, floorf(float(card) / 13.0) * ch, cw, ch)
		tr.texture = at
	return tr

# --- interaction (called from main._shop_interact / _update_prompts) ---

func _near(pos: Vector3, d: float) -> bool:
	return _player.global_position.distance_to(pos) < d

func has_open_panel() -> bool:
	return not _seated.is_empty() or (_root != null and _root.mouse_filter == Control.MOUSE_FILTER_STOP)

func handle_interact() -> void:
	if _main == null or _site.is_empty() or not _seated.is_empty():
		return
	if _near(_site["exit_pos"], 2.4):
		_close_panel()
		_main.call("_exit_shop")
		return
	for cp in _cz["cage_pos"]:
		if _near(cp, 2.6):
			_open_cage(false)
			return
	if _near(_cz["vip_cage_pos"], 2.6):
		_open_cage(true)
		return
	if _near(_cz["info_pos"], 2.6):
		_open_info()
		return
	if _near(_cz["circle_pos"], 2.6):
		_open_circle()
		return
	for b in _site["buys"]:
		if _near(b["pos"], 2.2):
			_main.call("_buy", b)
			return
	for t in _cz["tables"]:
		if _near(t["seat_pos"], 2.0):
			_seat(t)
			return
	if _near(_cz["slot_pos"], 2.4):
		_open_slot()
		return

func hint_text() -> String:
	if not _seated.is_empty():
		return ""
	if _near(_site["exit_pos"], 2.4):
		return "F / ACT: カジノを出る"
	for cp in _cz["cage_pos"]:
		if _near(cp, 2.6):
			return "F / ACT: キャッシャー（チップ購入・換金）"
	if _near(_cz["vip_cage_pos"], 2.6):
		return "F / ACT: VIPキャッシャー"
	if _near(_cz["info_pos"], 2.6):
		return "F / ACT: インフォメーション"
	if _near(_cz["circle_pos"], 2.6):
		return "F / ACT: NEON CIRCLE窓口"
	for b in _site["buys"]:
		if _near(b["pos"], 2.2):
			return "F / ACT: %sを買う €$%d" % [String(b["label"]), int(b["price"])]
	for t in _cz["tables"]:
		if _near(t["seat_pos"], 2.0):
			if bool(t["vip"]) and not _is_gold():
				return "%s（VIP: GOLDランクで解放）" % String(t["name"])
			return "F / ACT: %sに着席（ミニマム %d）" % [String(t["name"]), int(t["min_bet"])]
	if _near(_cz["slot_pos"], 2.4):
		return "F / ACT: スロットで遊ぶ（1回 25）"
	return ""

# --- seating -------------------------------------------------------------

func _seat(t: Dictionary) -> void:
	if bool(t["vip"]) and not _is_gold():
		_toast("VIP卓は NEON CIRCLE GOLDランク（累計ベット €$1,000,000）で解放される")
		return
	if String(t["kind"]) == "poker" and _chips() < 2500:
		_toast("ポーカーのバイインは 2,500 チップ — キャッシャーで購入しよう")
		return
	_banner_t = 0.0
	_banner.hide()
	_seated = t
	_seat_back = (t["seat_pos"] as Vector3) + Vector3(0, 0, 1.1)
	_player.global_position = (t["seat_pos"] as Vector3) + Vector3(0, 0.05, 0)
	if _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = Vector3.ZERO
	_player.set("input_enabled", false)
	var yaw: float = float(t["seat_yaw"])
	_player.set("yaw", yaw)
	_player.set("_yaw_t", yaw)
	var pitch: float = -0.34 if String(t["kind"]) != "roulette" else -0.42
	_player.set("pitch", pitch)
	_player.set("_pitch_t", pitch)
	_player.set("_model_yaw", yaw + PI)
	var model: Node = _player.get("_model")
	if model is Node3D:
		(model as Node3D).rotation.y = yaw + PI
	if String(t["kind"]) in ["bj", "roulette"] and t.has("table_pos"):
		_table_view = preload("res://casino/table_presentation.gd").new()
		_main.add_child(_table_view)
		_table_view.setup(t, _card_atlas, _card_back)
		if model is Node3D:
			_table_model_was_visible = model.visible
			model.hide()
		var hud: Node = _main.get("hud")
		hud.hide()
	match String(t["kind"]):
		"bj":
			_player.call("set_camera_dist", 2.3)
			_open_bj()
		"roulette":
			_player.call("set_camera_dist", 3.1)
			_open_roulette()
		"poker":
			_player.call("set_camera_dist", 2.9)
			_open_poker()

func _clear_table_view() -> void:
	if is_instance_valid(_table_view):
		_table_view.queue_free()
		_table_view = null
		_main.get("hud").show()
		var model: Node3D = _player.get("_model")
		if model != null:
			model.visible = _table_model_was_visible
		var camera: Camera3D = _player.get("_camera")
		if camera != null:
			camera.make_current()
	_bj_reveal.clear()
	_bj_reveal_count = 0
	_bj_reveal_t = 0.0
	_bj_deal_lock = 0.0

func _unseat() -> void:
	_settle_bj()
	_clear_table_view()
	_close_panel()
	_bj = null
	_pk = null
	_pk_phase = ""
	_spin.clear()
	_roulette_result_hold = 0.0
	if _ball != null:
		_ball.visible = false
	_seated = {}
	_player.global_position = _seat_back
	if _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = Vector3.ZERO
	_player.set("input_enabled", true)
	_player.call("set_camera_dist", float(_site.get("cam_dist", 3.4)))

func force_leave() -> void:
	_settle_bj()
	if not _seated.is_empty():
		_player.set("input_enabled", true)
		# death while seated: the stack goes back to the chip balance
		if _pk != null:
			_main.set("chips", _chips() + _pk_player_stack())
		_seated = {}
		_pk = null
		_pk_phase = ""
	_clear_table_view()
	_bj = null
	_close_panel()
	_spin.clear()
	_roulette_result_hold = 0.0
	if _ball != null:
		_ball.visible = false

func _pk_player_stack() -> int:
	if _pk == null:
		return 0
	var pls: Array = _pk.get("players")
	if pls.is_empty():
		return 0
	return int(pls[0]["stack"])

# --- per-frame: patrols, chandeliers, VIP gate, animations --------------

# Printed outside rows end at the number grid; the rightmost strip is blank.
const ROULETTE_DOZEN_ROW := Rect2(573, 660, 1317, 115)
const ROULETTE_OUTSIDE_ROW := Rect2(573, 810, 1317, 125)

func _felt_row_center(bounds: Rect2, index: int, count: int) -> Vector2:
	return Vector2(bounds.position.x + (index + 0.5) * bounds.size.x / count, bounds.get_center().y)

func tick(delta: float) -> void:
	if OS.has_feature("ios") and not SafeArea.visible_rect(get_viewport()).is_equal_approx(_safe_ui_rect):
		_layout_safe_ui()
	if _bj_deal_lock > 0.0:
		_bj_deal_lock = maxf(0.0, _bj_deal_lock - delta)
		if _bj_deal_lock == 0.0 and _bj != null:
			_render_bj()
	if _banner_t > 0.0:
		_banner_t -= delta
		if _banner_t <= 0.0:
			_banner.visible = false
	_vip_warned_cd = maxf(0.0, _vip_warned_cd - delta)
	# chandeliers slowly turn
	for ch in _cz.get("chandeliers", []):
		(ch as Node3D).rotation.y += delta * 0.12
	# patrols walk their loops (only while the player is inside)
	for ps in _patrol_state:
		var node: Node3D = ps["node"]
		var pts: Array = ps["points"]
		if pts.size() < 2:
			continue
		var target: Vector3 = pts[(int(ps["seg"]) + 1) % pts.size()]
		var pos: Vector3 = node.global_position
		var to: Vector3 = target - pos
		to.y = 0.0
		var dist: float = to.length()
		if dist < 0.4:
			ps["seg"] = (int(ps["seg"]) + 1) % pts.size()
			continue
		var step: Vector3 = to / dist * minf(float(ps["speed"]) * delta, dist)
		node.global_position = pos + step
		node.rotation.y = lerp_angle(node.rotation.y, atan2(to.x, to.z), clampf(delta * 6.0, 0.0, 1.0))
	# VIP gate: the salon is GOLD-only; gently push non-members out
	if _seated.is_empty() and not _is_gold():
		var c: Vector3 = _cz["center"]
		var lp := Vector2(_player.global_position.x - c.x, _player.global_position.z - c.z)
		if (_cz["vip_rect"] as Rect2).has_point(lp):
			_player.global_position = _cz["vip_door_out"]
			if _vip_warned_cd <= 0.0:
				_vip_warned_cd = 4.0
				_toast("VIPサロンは GOLDランク専用 — ボディガードに止められた")
	# The last beat also waits for the final card to finish moving.
	if _bj_reveal_t > 0.0:
		_bj_reveal_t = maxf(0.0, _bj_reveal_t - delta)
		if _bj_reveal_t == 0.0:
			if not _bj_reveal.is_empty():
				_bj_reveal.pop_front()
				_bj_reveal_count = _bj_reveal.size()
				_bj_reveal_t = 0.58
			elif not is_instance_valid(_table_view):
				var returned: int = _bj.call("total_returned")
				_show_banner("ブラックジャック 戻し %d チップ" % returned, 2.6)
			_render_bj()
	# roulette spin animation
	if not _spin.is_empty():
		_tick_spin(delta)
	if _roulette_result_hold > 0.0:
		_roulette_result_hold = maxf(0.0, _roulette_result_hold - delta)
		if _roulette_result_hold == 0.0 and _seated.get("kind") == "roulette":
			_render_roulette()
	# poker CPU pacing
	if _pk != null and _pk_phase == "play":
		_pk_wait -= delta
		if _pk_wait <= 0.0:
			_pk_wait = 0.85
			_poker_step()
	if _pk != null and _pk_phase == "showdown":
		_pk_show_t -= delta
		if _pk_show_t <= 0.0:
			_poker_next_hand_or_rebuy()

# --- cage / info / circle / slot panels ----------------------------------

func _open_cage(vip: bool) -> void:
	_cage_vip = vip
	var vb := _open_panel("キャッシャー CASHIER" + (" (VIP)" if vip else ""), Vector2(560, 470))
	var info := _mk_label("レート: €$1 = 1 CHIP\n所持金 €$%d ／ チップ %d" % [_money(), _chips()], 22, CpUi.ICY)
	info.name = "CageInfo"
	vb.add_child(info)
	vb.add_child(_mk_label("金額を選んでください", 20, CpUi.CYAN))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for amt in [100, 500, 1000, 2500, 10000]:
		var b := _mk_button(str(amt), CpUi.CYAN, 96)
		b.pressed.connect(func() -> void:
			_cage_amount = amt
			_refresh_cage(vb))
		row.add_child(b)
	vb.add_child(row)
	var amt_label := _mk_label("", 26, GOLD)
	amt_label.name = "CageAmount"
	vb.add_child(amt_label)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	var buy := _mk_button("チップを買う", CpUi.YELLOW, 170)
	buy.pressed.connect(func() -> void:
		if _money() < _cage_amount:
			_toast("€$が足りない（チップ %d には €$%d 必要）" % [_cage_amount, _cage_amount])
			return
		_main.set("money", _money() - _cage_amount)
		_main.set("chips", _chips() + _cage_amount)
		_toast("チップ %d を購入した" % _cage_amount)
		_refresh_cage(vb)
		_refresh_bal(vb))
	row2.add_child(buy)
	var sell := _mk_button("換金する", CpUi.CYAN, 170)
	sell.pressed.connect(func() -> void:
		if _chips() < _cage_amount:
			_toast("チップが足りない（所持 %d）" % _chips())
			return
		_main.set("chips", _chips() - _cage_amount)
		_main.set("money", _money() + _cage_amount)
		_toast("チップ %d を €$%d に換金した" % [_cage_amount, _cage_amount])
		_refresh_cage(vb)
		_refresh_bal(vb))
	row2.add_child(sell)
	var sell_all := _mk_button("全額換金", CpUi.CYAN, 140)
	sell_all.pressed.connect(func() -> void:
		if _chips() <= 0:
			_toast("換金できるチップがない")
			return
		_main.set("money", _money() + _chips())
		_main.set("chips", 0)
		_toast("チップを全額換金した")
		_refresh_cage(vb)
		_refresh_bal(vb))
	row2.add_child(sell_all)
	vb.add_child(row2)
	if _chips() <= 0 and _money() < 100:
		vb.add_child(_mk_label("手持ちが尽きた… 街のJOBキオスクで仕事をすれば €$を稼げる。", 20, PINK))
	var close := _mk_button("閉じる", CpUi.CYAN_DIM, 140)
	close.pressed.connect(_close_panel)
	vb.add_child(close)
	_refresh_cage(vb)

func _refresh_cage(vb: VBoxContainer) -> void:
	var info: Label = vb.find_child("CageInfo", true, false) as Label
	if info != null:
		info.text = "レート: €$1 = 1 CHIP\n所持金 €$%d ／ チップ %d" % [_money(), _chips()]
	var amt: Label = vb.find_child("CageAmount", true, false) as Label
	if amt != null:
		amt.text = "選択中: %d チップ" % _cage_amount

func _open_info() -> void:
	var vb := _open_panel("インフォメーション", Vector2(640, 520), true)
	var txt := """ようこそ CASINO NEON PEARL へ。

■ チップ: 入口脇のキャッシャー（CASHIER）で €$ をチップに交換します（€$1 = 1チップ）。換金も同じ窓口で。
■ ブラックジャック: 中央ピットの卓。6デッキ、BJ配当 3:2、スプリット/ダブル/インシュランス対応。
■ ルーレット: ピット中央の2卓。ヨーロピアン（シングルゼロ）で全ベット種が使えます。
■ ポーカー: 奥のガラス室。テキサスホールデム、バイイン 2,500、ブラインド 25/50。
■ VIPサロン: 北東の区画は NEON CIRCLE GOLD ランク（累計ベット €$1,000,000）で解放。高額卓と専用キャッシャーがあります。
■ NEON CIRCLE: 総ベット €$100 ごとに 1pt。SILVER（1,000pt）/ GOLD（10,000pt）。
お金に困ったら街のJOBキオスクへ。カジノは借金を取り扱いません。"""
	vb.add_child(_mk_label(txt, 20, CpUi.ICY))
	var close := _mk_button("閉じる", CpUi.CYAN_DIM, 140)
	close.pressed.connect(_close_panel)
	(vb.get_meta("actions_parent") as VBoxContainer).add_child(close)

func _open_circle() -> void:
	var vb := _open_panel("NEON CIRCLE", Vector2(520, 400))
	var p: int = _points()
	var next_txt: String = "最高ランクです"
	if p < 1000:
		next_txt = "SILVER まで あと %d pt" % (1000 - p)
	elif p < 10000:
		next_txt = "GOLD（VIP解放）まで あと %d pt" % (10000 - p)
	vb.add_child(_mk_label("ランク: %s\nポイント: %d pt（累計ベット €$%d）\n%s" % [
		_rank(), p, int(_main.get("casino_stats")["total_bet"]), next_txt], 24, CpUi.ICY))
	vb.add_child(_mk_label("GOLD で VIPサロン（高額卓・専用キャッシャー）が解放されます。ポイントに現金価値はありません。", 19, CpUi.CYAN))
	var close := _mk_button("閉じる", CpUi.CYAN_DIM, 140)
	close.pressed.connect(_close_panel)
	vb.add_child(close)

func _open_slot() -> void:
	var vb := _open_panel("NEON SLOTS", Vector2(480, 430))
	vb.add_child(_mk_label("1回 25 チップ — 777 で 2,500！", 20, CpUi.CYAN))
	var reels := HBoxContainer.new()
	reels.alignment = BoxContainer.ALIGNMENT_CENTER
	reels.add_theme_constant_override("separation", 16)
	_slot_reels.clear()
	for i in range(3):
		var rl := _mk_label("7", 64, GOLD)
		rl.custom_minimum_size = Vector2(84, 96)
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		reels.add_child(rl)
		_slot_reels.append(rl)
	vb.add_child(reels)
	var res := _mk_label("", 24, CpUi.ICY)
	res.name = "SlotResult"
	vb.add_child(res)
	var spin := _mk_button("SPIN", CpUi.YELLOW, 160)
	spin.pressed.connect(func() -> void:
		if _chips() < 25:
			_toast("チップが足りない — キャッシャーで購入しよう")
			return
		_main.set("chips", _chips() - 25)
		_track_bet(25)
		var syms: Array = ["7", "BAR", "★", "◆", "●", "▲"]
		var weights: Array = [1, 3, 4, 5, 6, 7]
		var got: Array = []
		for i in range(3):
			var tot: int = 0
			for w in weights:
				tot += int(w)
			var r: int = _rng.randi() % tot
			var acc: int = 0
			var pick: int = 0
			for j in range(weights.size()):
				acc += int(weights[j])
				if r < acc:
					pick = j
					break
			got.append(syms[pick])
			(_slot_reels[i] as Label).text = String(got[i])
		var pay: int = 0
		if got[0] == got[1] and got[1] == got[2]:
			pay = {"7": 2500, "BAR": 500, "★": 300, "◆": 150, "●": 100, "▲": 80}[String(got[0])]
		elif (got.count("7") == 2):
			pay = 50
		if pay > 0:
			_main.set("chips", _chips() + pay)
			_track_return(pay)
			(res as Label).text = "当たり！ +%d チップ" % pay
		else:
			(res as Label).text = "はずれ…"
		_refresh_bal(vb))
	vb.add_child(spin)
	vb.add_child(_mk_label("配当: 777=2500 / BAR=500 / ★=300 / ◆=150 / ●=100 / ▲=80 / 7が2つ=50", 17, CpUi.CYAN))
	var close := _mk_button("閉じる", CpUi.CYAN_DIM, 140)
	close.pressed.connect(_close_panel)
	vb.add_child(close)

# --- blackjack -------------------------------------------------------------

func _open_bj() -> void:
	_bj = null
	_bj_settled = true
	if _bj_bet < int(_seated["min_bet"]):
		_bj_bet = int(_seated["min_bet"])
	_render_bj()

func _bj_total_text(cards: Array, natural_allowed: bool = true) -> String:
	if cards.is_empty():
		return ""
	var v: Dictionary = BJL.hand_value(cards)
	if natural_allowed and bool(v["is_blackjack"]):
		return "BLACKJACK"
	if bool(v["is_bust"]):
		return "%d バースト" % int(v["total"])
	if bool(v["soft"]) and int(v["total"]) < 21:
		return "%d/%d" % [int(v["total"]) - 10, int(v["total"])]
	return str(int(v["total"]))

# Centers of the printed betting spots on the blackjack felt, from left to right.
const BJ_BET_SPOTS := [
	Vector3(-0.56, 0.851, 0.34), Vector3(-0.30, 0.851, 0.43),
	Vector3(0.0, 0.851, 0.46),
	Vector3(0.30, 0.851, 0.43), Vector3(0.56, 0.851, 0.34),
]
const BJ_HAND_SPOTS := [[2], [1, 3], [0, 2, 4], [0, 1, 3, 4]]

func _sync_bj_table() -> void:
	if not is_instance_valid(_table_view) or (_bj != null and _table_view.blackjack_result_shown):
		return
	_table_view.clear_chips()
	if _bj == null:
		_table_view.blackjack_result_shown = false
		_table_view.clear_cards()
		_table_view.place_stack(BJ_BET_SPOTS[2], _bj_bet)
		return
	var dealer: Array = _bj.get("dealer_cards")
	var hands: Array = _bj.get("player_hands")
	var visible_count := _bj_visible_dealer_count(dealer.size())
	var concealed := visible_count < 2
	var first_deal: bool = _table_view.cards.is_empty()
	var player_depth := 0.22 if hands.size() == 1 else 0.18
	var player_card_width := 0.202 if hands.size() == 1 else 0.14
	var longest := dealer.size()
	for hand in hands:
		longest = maxi(longest, (hand["cards"] as Array).size())
	for ci in range(longest):
		for hi in range(hands.size()):
			var hand: Dictionary = hands[hi]
			if ci >= hand["cards"].size():
				continue
			var lane := (float(hi) - (float(hands.size()) - 1.0) * 0.5) * 0.44
			var count: int = hand["cards"].size()
			var lane_width := 1.25 if hands.size() == 1 else 0.30
			var spacing := minf(0.225, lane_width / maxf(1.0, count - 1.0))
			var offset := (float(ci) - (count - 1) * 0.5) * spacing
			_table_view.show_card("P%d_%d" % [hi, ci], int(hand["cards"][ci]),
				Vector3(lane + offset, 0.859, player_depth), ci * 0.29 if first_deal else 0.0, minf(player_card_width, spacing * 0.93))
		if ci < dealer.size() and (ci < 2 or ci < visible_count):
			var spacing := minf(0.225, 1.35 / maxf(1, dealer.size() - 1))
			_table_view.show_card("D%d" % ci, -1 if ci == 1 and concealed else int(dealer[ci]),
				Vector3((ci - (dealer.size() - 1) * 0.5) * spacing, 0.859, -0.095), 0.14 + ci * 0.29 if first_deal else 0.0, minf(0.202, spacing * 0.93))
	if not hands.is_empty():
		var spots: Array = BJ_HAND_SPOTS[hands.size() - 1]
		for hi in range(hands.size()):
			_table_view.place_stack(BJ_BET_SPOTS[spots[hi]], int(hands[hi]["bet"]))
		if String(_bj.get("phase")) == "done" and _bj_reveal_t <= 0.0:
			var outcomes: Array = _bj.call("results")
			for hi in range(outcomes.size()):
				_table_view.settle_blackjack_stack(BJ_BET_SPOTS[spots[hi]],
					int(hands[hi]["bet"]), int(outcomes[hi]["returned"]))
			_table_view.blackjack_result_shown = true

func _bj_score(text: String, accent: Color, node_name: String, fade_in: bool = false) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.name = node_name
	badge.custom_minimum_size = Vector2(132, 45)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_END
	badge.add_theme_stylebox_override("panel", CpUi.style(Vector2i(160, 48),
		Color(0.033, 0.069, 0.10), accent, 8.0, 2.0))
	var value := _mk_label(text if text != "" else "—", 34 if text.length() < 6 else 26, accent)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	badge.add_child(value)
	if fade_in and not text.is_empty():
		value.modulate.a = 0.4
		value.create_tween().tween_property(value, "modulate:a", 1.0, 0.20)
	return badge

func _focus_panel(panel: Control) -> void:
	if not is_instance_valid(panel) or panel.get_parent() != _root:
		return
	for node in panel.find_children("*", "BaseButton", true, false):
		if node.is_visible_in_tree() and not node.disabled:
			node.grab_focus()
			return

func _open_bj_table() -> VBoxContainer:
	_close_panel()
	_bottom_panel_height = 0.0
	var overlay := Control.new()
	overlay.name = "BlackjackTableHUD"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(overlay)
	_bj_safe_hud = overlay
	overlay.tree_exiting.connect(func() -> void: _bj_safe_hud = null)
	_layout_safe_ui()

	var balance := _mk_label("チップ %d" % _chips(), 21, CpUi.ICY)
	balance.name = "BalLabel"
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	overlay.add_child(balance)
	balance.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	balance.offset_left = -300
	balance.offset_right = -36
	balance.offset_top = 22

	var footer := PanelContainer.new()
	footer.name = "BlackjackFooter"
	var footer_style := _panel_style(920, 116).duplicate() as StyleBox
	footer_style.content_margin_top = 7.0
	footer_style.content_margin_bottom = 7.0
	footer.add_theme_stylebox_override("panel", footer_style)
	overlay.add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 32
	footer.offset_right = -32
	footer.offset_top = -126
	footer.offset_bottom = -12
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 5)
	footer.add_child(controls)
	_focus_panel.call_deferred(overlay)
	return controls

func _place_bj_score(row: HBoxContainer, overlay: Control, height_fraction: float) -> void:
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var caption := row.get_child(0) as Label
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	overlay.add_child(row)
	row.anchor_left = 0.72
	row.anchor_right = 0.97
	row.anchor_top = height_fraction
	row.anchor_bottom = height_fraction
	row.grow_vertical = Control.GROW_DIRECTION_BOTH

func _render_bj() -> void:
	_sync_bj_table()
	var tabletop := is_instance_valid(_table_view) and _card_atlas != null
	var vb := _open_bj_table() if tabletop else _open_panel("ブラックジャック", Vector2(700, 560), true)
	var overlay := vb.get_parent().get_parent() as Control if tabletop else null
	# dealer row
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 6)
	drow.add_child(_mk_label("ディーラー", 22, PINK))
	var dtotal: String = ""
	if _bj != null:
		var dc: Array = _bj.get("dealer_cards")
		var shown := _bj_visible_dealer_count(dc.size())
		var hide_hole := shown == 1
		for i in range(shown if not is_instance_valid(_table_view) or _card_atlas == null else 0):
			drow.add_child(_card_rect(int(dc[i]), false, 54))
		if hide_hole and dc.size() > 1 and (not is_instance_valid(_table_view) or _card_atlas == null):
			drow.add_child(_card_rect(0, true, 54))
		if not hide_hole and shown == dc.size() and _bj_reveal_t <= 0.0:
			dtotal = _bj_total_text(dc)
	else:
		drow.add_child(_mk_label("ベットして「配る」を押してください", 20, CpUi.CYAN))
	drow.add_child(_bj_score(dtotal, Color(1.0, 0.66, 0.81), "DealerScore", true))
	if tabletop:
		if _bj != null:
			_place_bj_score(drow, overlay, 0.25)
		else:
			drow.free()
	else:
		vb.add_child(drow)
	# player hands
	if _bj != null:
		var hands: Array = _bj.get("player_hands")
		for hi in range(hands.size()):
			var h: Dictionary = hands[hi]
			var hrow := HBoxContainer.new()
			hrow.add_theme_constant_override("separation", 6)
			var mark: String = "▶ " if hi == int(_bj.get("active_hand")) and String(_bj.get("phase")) == "player" else ""
			var hand_caption := "%s手 %d（ベット %d）" % [mark, hi + 1, int(h["bet"])]
			if tabletop:
				hand_caption = "あなた" if hands.size() == 1 else "%s手 %d" % [mark, hi + 1]
			hrow.add_child(_mk_label(hand_caption, 18 if tabletop else 20, CpUi.ICY))
			if not is_instance_valid(_table_view) or _card_atlas == null:
				for c in h["cards"]:
					hrow.add_child(_card_rect(int(c), false, 54))
			var score_color := Color(0.57, 0.96, 1.0)
			if h["cards"].size() >= 2 and _bj_deal_lock <= 0.0:
				var score: Dictionary = BJL.hand_value(h["cards"])
				if score["is_bust"]:
					score_color = Color(1.0, 0.53, 0.55)
				elif score["is_blackjack"] and not h["split"]:
					score_color = Color(1.0, 0.81, 0.42)
			hrow.add_child(_bj_score(_bj_total_text(h["cards"], not h["split"]) if _bj_deal_lock <= 0.0 else "",
				score_color, "PlayerScore%d" % hi))
			if tabletop:
				_place_bj_score(hrow, overlay, 0.54 if hands.size() == 1 else 0.40 + hi * 0.085)
			else:
				vb.add_child(hrow)
	var st := _mk_label("", 19 if tabletop else 23, CpUi.ICY)
	if tabletop:
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.name = "BjStatus"
	vb.add_child(st)
	# controls by phase
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	var actions := vb if tabletop else vb.get_meta("actions_parent") as VBoxContainer
	actions.add_child(crow)
	var phase: String = "bet" if _bj == null else String(_bj.get("phase"))
	if phase == "done" and _bj_reveal_t > 0.0:
		phase = "reveal"
	if _bj_deal_lock > 0.0 and phase != "reveal":
		phase = "dealing"
	match phase:
		"dealing":
			st.text = "カードを配っています…"
		"bet":
			st.text = "ベット %d チップ ／ 最低 %d" % [_bj_bet, int(_seated["min_bet"])]
			for d in [25, 100, 500, 1000]:
				var db := _mk_button("+%d" % d, CpUi.CYAN, 92)
				db.pressed.connect(func() -> void:
					_bj_bet += d
					_render_bj())
				crow.add_child(db)
			var clr := _mk_button("クリア", CpUi.CYAN_DIM, 96)
			clr.pressed.connect(func() -> void:
				_bj_bet = 0
				_render_bj())
			crow.add_child(clr)
			var deal := _mk_button("配る", CpUi.YELLOW, 120)
			deal.pressed.connect(_bj_deal)
			crow.add_child(deal)
		"insurance":
			var ins_amt: int = _bj_bet / 2
			st.text = "ディーラーのアップカードは A — インシュランス（%d チップ、配当2:1）を買いますか？" % ins_amt
			var yes := _mk_button("買う", CpUi.YELLOW, 120)
			yes.pressed.connect(func() -> void:
				if _chips() < ins_amt:
					_toast("チップが足りない")
					return
				_main.set("chips", _chips() - ins_amt)
				_track_bet(ins_amt)
				_bj.call("take_insurance", ins_amt)
				_bj_after_action(false))
			crow.add_child(yes)
			var no := _mk_button("買わない", CpUi.CYAN, 120)
			no.pressed.connect(func() -> void:
				_bj.call("decline_insurance")
				_bj_after_action(false))
			crow.add_child(no)
		"player":
			st.text = "あなたの番です"
			var hit := _mk_button("ヒット" if tabletop else "HIT", CpUi.CYAN if tabletop else CpUi.YELLOW, 110)
			hit.disabled = not bool(_bj.call("can_hit"))
			hit.pressed.connect(func() -> void:
				_bj.call("hit")
				_bj_after_action())
			crow.add_child(hit)
			var stand := _mk_button("スタンド" if tabletop else "STAND", CpUi.CYAN, 110)
			stand.disabled = not bool(_bj.call("can_stand"))
			stand.pressed.connect(func() -> void:
				_bj.call("stand")
				_bj_after_action(false))
			crow.add_child(stand)
			var dbl := _mk_button("ダブル" if tabletop else "DOUBLE", CpUi.CYAN, 120)
			dbl.disabled = not bool(_bj.call("can_double"))
			dbl.pressed.connect(func() -> void:
				var h: Dictionary = (_bj.get("player_hands") as Array)[int(_bj.get("active_hand"))]
				var need: int = int(h["bet"])
				if _chips() < need:
					_toast("ダブルに必要なチップが足りない")
					return
				_main.set("chips", _chips() - need)
				_track_bet(need)
				_bj.call("double_down")
				_bj_after_action())
			crow.add_child(dbl)
			var spl := _mk_button("スプリット" if tabletop else "SPLIT", CpUi.CYAN, 110)
			spl.disabled = not bool(_bj.call("can_split"))
			spl.pressed.connect(func() -> void:
				var h2: Dictionary = (_bj.get("player_hands") as Array)[int(_bj.get("active_hand"))]
				var need2: int = int(h2["bet"])
				if _chips() < need2:
					_toast("スプリットに必要なチップが足りない")
					return
				_main.set("chips", _chips() - need2)
				_track_bet(need2)
				_bj.call("split_pair")
				_bj_after_action())
			crow.add_child(spl)
		"reveal":
			st.text = "ディーラーがカードを開いています…"
		"done":
			st.text = _bj_result_text()
			var wagered: int = int(_bj.get("insurance_bet"))
			for hand in _bj.get("player_hands"):
				wagered += int(hand["bet"])
			var net: int = int(_bj.call("total_returned")) - wagered
			var reward_color := Color(1.0, 0.81, 0.42) if net > 0 else CpUi.ICY
			if net < 0:
				reward_color = Color(1.0, 0.65, 0.67)
			st.add_theme_color_override("font_color", reward_color)
			if tabletop:
				var result := "勝ち ＋%d" % net if net > 0 else ("負け −%d" % -net if net < 0 else "引き分け")
				st.text = "%s   ｜   ベット %d   戻し %d" % [result, wagered, int(_bj.call("total_returned"))]
			else:
				st.add_theme_font_size_override("font_size", 26)
			var again := _mk_button("もう一回", CpUi.YELLOW, 130)
			again.pressed.connect(func() -> void:
				_bj = null
				_bj_settled = true
				_render_bj())
			crow.add_child(again)
	var leave := _mk_button("離席", CpUi.RED, 100)
	leave.pressed.connect(func() -> void:
		if _bj != null and String(_bj.get("phase")) != "done":
			_toast("ハンドを放棄して離席した（ベットは没収）")
		_unseat())
	crow.add_child(leave)
	if tabletop:
		for button in crow.get_children():
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size.x = 0
			button.add_theme_font_size_override("font_size", 19)
			if button.text in ["ヒット", "スタンド"]:
				button.size_flags_stretch_ratio = 1.5
				button.add_theme_stylebox_override("normal", CpUi.style(Vector2i(180, 56), Color(0.035, 0.22, 0.26), CpUi.CYAN, 10.0, 2.0))
		if phase == "reveal":
			overlay.get_node("BalLabel").text = "チップ %d" % _bj_reveal_balance
	else:
		_refresh_bal(vb)
		if phase == "reveal":
			vb.find_child("BalLabel", true, false).text = "チップ %d" % _bj_reveal_balance

var _bj_reveal_count: int = 0

func _bj_visible_dealer_count(count: int) -> int:
	return count - _bj_reveal_left() if String(_bj.get("phase")) == "done" else 1

func _bj_reveal_left() -> int:
	return _bj_reveal_count

func _bj_deal() -> void:
	if _bj != null:
		return
	var min_b: int = int(_seated["min_bet"])
	if _bj_bet < min_b:
		_toast("ミニマムベットは %d チップ" % min_b)
		return
	if _bj_bet > _chips():
		_toast("チップが足りない")
		return
	if _bj_shoe == null or bool(_bj_shoe.call("needs_shuffle")):
		_bj_shoe = BJL.Shoe.new(_rng)
		_toast("新しいシューにシャッフルした（6デッキ）")
	_main.set("chips", _chips() - _bj_bet)
	_track_bet(_bj_bet)
	_bj = BJL.Session.new()
	_bj.call("start", _bj_bet, _bj_shoe)
	_bj_settled = false
	_bj_deal_lock = 0.95
	_bj_after_action()

func _bj_after_action(player_received_cards: bool = true) -> void:
	if _bj == null:
		return
	if player_received_cards:
		_bj_deal_lock = maxf(0.55, _bj_deal_lock)
	if String(_bj.get("phase")) == "done":
		# Save the financial result before pacing the visible reveal.
		_bj_reveal_balance = _chips()
		_settle_bj()
		_bj_reveal_count = maxi(1, (_bj.get("dealer_cards") as Array).size() - 1)
		_bj_reveal.clear()
		for i in range(_bj_reveal_count):
			_bj_reveal.append(i)
		_bj_reveal_t = maxf(0.45, _bj_deal_lock + 0.15)
	_render_bj()

func _bj_result_text() -> String:
	if _bj == null:
		return ""
	var parts: Array = []
	var res: Array = _bj.call("results")
	for i in range(res.size()):
		var r: Dictionary = res[i]
		var oc: String = {"blackjack": "ブラックジャック！", "win": "勝ち", "dealer_bust": "ディーラーがバースト — 勝ち",
			"lose": "負け", "bust": "バースト — 負け", "push": "プッシュ（引き分け）"}.get(String(r["outcome"]), String(r["outcome"]))
		parts.append("手%d: %s（戻し %d）" % [i + 1, oc, int(r["returned"])])
	var ins_bet: int = int(_bj.get("insurance_bet"))
	if ins_bet > 0:
		var dv: Dictionary = BJL.hand_value(_bj.get("dealer_cards"))
		if bool(dv["is_blackjack"]):
			parts.append("インシュランス的中（戻し %d）" % (ins_bet * 3))
		else:
			parts.append("インシュランスは外れ")
	return " ／ ".join(parts)

func _settle_bj() -> void:
	if _bj == null or _bj_settled or String(_bj.get("phase")) != "done":
		return
	_bj_settled = true
	var total: int = int(_bj.call("total_returned"))
	if total > 0:
		_main.set("chips", _chips() + total)
		_track_return(total)
	_main.call("save_game")

# --- roulette ---------------------------------------------------------------

var _roul_result: String = ""

func _open_roulette() -> void:
	if _seated.has("wheel"):
		Wheel.add_numbers(_seated["wheel"]["pivot"])
	_roul_bets.clear()
	_roul_first = -1
	_roul_result = ""
	_render_roulette()

func _roul_key(b: Dictionary) -> String:
	var ns: Array = (b["numbers"] as Array).duplicate()
	ns.sort()
	return "%s|%d" % [",".join(ns.map(func(x: Variant) -> String: return str(x))), int(b["payout"])]

func _roul_total() -> int:
	var t: int = 0
	for b in _roul_bets:
		t += int(b["amount"])
	return t

func _roul_add(bet: Dictionary) -> void:
	if _roul_total() + _roul_denom > _chips():
		_toast("チップが足りない")
		return
	var key: String = _roul_key(bet)
	for b in _roul_bets:
		if _roul_key(b) == key:
			b["amount"] = int(b["amount"]) + _roul_denom
			_render_roulette()
			return
	bet["amount"] = _roul_denom
	_roul_bets.append(bet)
	_render_roulette()

func _roul_adjacent(a: int, b: int) -> bool:
	if a == b:
		return false
	if a == 0:
		return b >= 1 and b <= 3
	if b == 0:
		return a >= 1 and a <= 3
	var ca: int = (a - 1) / 3
	var ra: int = (a - 1) % 3
	var cb: int = (b - 1) / 3
	var rb: int = (b - 1) % 3
	return (ca == cb and absi(ra - rb) == 1) or (ra == rb and absi(ca - cb) == 1)

func _roul_tap(n: int) -> void:
	match _roul_mode:
		"straight":
			_roul_add(ROL.straight(n))
		"split":
			if _roul_first < 0:
				_roul_first = n
				_toast("スプリット: 隣の数字をもう1つタップ")
				_render_roulette()
			else:
				var first := _roul_first
				_roul_first = -1
				if _roul_adjacent(first, n):
					_roul_add(ROL.split(first, n))
				else:
					_toast("隣り合った数字のペアだけスプリットできる")
					_render_roulette()
		"street":
			if n == 0:
				_toast("0 にストリートはない")
				return
			_roul_add(ROL.street(((n - 1) / 3) * 3 + 1))
		"corner":
			if n == 0:
				_toast("0 にコーナーはない")
				return
			var ac: int = mini((n - 1) / 3, 10)
			var ar: int = mini((n - 1) % 3, 1)
			_roul_add(ROL.corner(ac * 3 + ar + 1))
		"sixline":
			if n == 0:
				_toast("0 にラインはない")
				return
			_roul_add(ROL.sixline(mini((n - 1) / 3, 10) * 3 + 1))

func _num_button(n: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(42, 46)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", Color.WHITE)
	var col: Color = Color(0.04, 0.3, 0.1) if n == 0 else (Color(0.5, 0.04, 0.07) if ROL.color_of(n) == 1 else Color(0.05, 0.05, 0.08))
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.border_color = Color(0.9, 0.9, 0.9, 0.55)
	sb.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = col.lightened(0.35)
	b.add_theme_stylebox_override("hover", sb2)
	b.add_theme_stylebox_override("pressed", sb2)
	var amt: int = 0
	for bet in _roul_bets:
		if (bet["numbers"] as Array) == [n]:
			amt = int(bet["amount"])
	b.text = str(n) if amt == 0 else "%d\n%d" % [n, amt]
	if _roul_first == n:
		b.modulate = Color(1.6, 1.6, 0.8)
	b.pressed.connect(func() -> void: _roul_tap(n))
	return b

# Match the printed texture coordinates from blender/paint_casino.py.
func _roulette_felt_position(bet: Dictionary) -> Vector2:
	var label: String = bet["label"]
	var outside := ["low 1-18", "even", "red", "black", "odd", "high 19-36"]
	var cell := outside.find(label)
	if cell >= 0:
		return _felt_row_center(ROULETTE_OUTSIDE_ROW, cell, 6)
	if label.begins_with("dozen "):
		return _felt_row_center(ROULETTE_DOZEN_ROW, int(label.get_slice(" ", 1)) - 1, 3)
	if label.begins_with("column "):
		return Vector2(1960, 80 + (3.5 - int(label.get_slice(" ", 1))) * 545 / 3)
	var numbers: Array = bet["numbers"]
	var sample := Vector2.ZERO
	for number in numbers:
		if int(number) == 0:
			sample += Vector2(611.5, 352.5)
		else:
			var index := int(number) - 1
			sample += Vector2(650 + (floori(float(index) / 3) + 0.5) * 1240 / 12,
				80 + (index % 3 + 0.5) * 545 / 3)
	sample /= numbers.size()
	if numbers.size() == 2 and 0 in numbers:
		var adjacent: int = numbers[1] if numbers[0] == 0 else numbers[0]
		return Vector2(650, 80 + (adjacent - 0.5) * 545 / 3)
	if label.begins_with("street ") or label.begins_with("sixline "):
		sample.y = 625
	return sample

const ROULETTE_MODES := ["straight", "split", "street", "corner", "sixline"]
const ROULETTE_MODE_NAMES := ["ストレート", "スプリット", "ストリート", "コーナー", "ライン"]
const ROULETTE_CHIPS := [25, 100, 500, 1000, 5000]

func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(_table_view) or _seated.get("kind") != "roulette" or not _spin.is_empty() or _roulette_result_hold > 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _bet_on_felt(_table_view.felt_pixel(event.position)):
			get_viewport().set_input_as_handled()

func _bet_on_felt(pixel: Vector2) -> bool:
	if Rect2(573, 80, 1457, 545).has_point(pixel):
		var row := floori((pixel.y - 80) * 3 / 545)
		if pixel.x < 650:
			_roul_tap(0)
		elif pixel.x < 1890:
			var column := floori((pixel.x - 650) * 12 / 1240)
			_roul_tap(column * 3 + row + 1)
		else:
			_roul_add(ROL.column(2 - row))
		return true
	if ROULETTE_DOZEN_ROW.has_point(pixel):
		_roul_add(ROL.dozen(floori((pixel.x - ROULETTE_DOZEN_ROW.position.x) * 3 / ROULETTE_DOZEN_ROW.size.x)))
		return true
	if ROULETTE_OUTSIDE_ROW.has_point(pixel):
		var bets := [ROL.low(), ROL.even(), ROL.red(), ROL.black(), ROL.odd(), ROL.high()]
		_roul_add(bets[floori((pixel.x - ROULETTE_OUTSIDE_ROW.position.x) * 6 / ROULETTE_OUTSIDE_ROW.size.x)])
		return true
	return false

func _roulette_touch_controls(vb: VBoxContainer) -> void:
	var settings := HBoxContainer.new()
	var mode := OptionButton.new()
	mode.add_theme_font_override("font", _font)
	mode.add_theme_font_size_override("font_size", 21)
	mode.custom_minimum_size = Vector2(158, 44)
	for name in ROULETTE_MODE_NAMES:
		mode.add_item(name)
	mode.select(ROULETTE_MODES.find(_roul_mode))
	mode.item_selected.connect(func(index: int) -> void:
		_roul_mode = ROULETTE_MODES[index]
		_roul_first = -1
		_render_roulette())
	settings.add_child(mode)
	var denom := OptionButton.new()
	denom.add_theme_font_override("font", _font)
	denom.add_theme_font_size_override("font_size", 21)
	denom.custom_minimum_size = Vector2(137, 44)
	for amount in ROULETTE_CHIPS:
		denom.add_item("%d チップ" % amount)
	denom.select(ROULETTE_CHIPS.find(_roul_denom))
	denom.item_selected.connect(func(index: int) -> void:
		_roul_denom = ROULETTE_CHIPS[index])
	settings.add_child(denom)
	var hint := "%d を選択中。隣の数字をタップ" % _roul_first if _roul_first >= 0 else "卓上をタップしてベット（最低 %d）" % int(_seated["min_bet"])
	settings.add_child(_mk_label(hint, 20, CpUi.ICY))
	vb.add_child(settings)

func _render_roulette() -> void:
	if is_instance_valid(_table_view):
		_table_view.frame_roulette_table()
		_table_view.clear_chips()
		for bet in _roul_bets:
			var numbers: Array = bet["numbers"]
			if numbers.is_empty():
				continue
			var sample := _roulette_felt_position(bet)
			_table_view.place_stack(Vector3(sample.x / 2048 * 3.0 - 1.5, 0.851,
				sample.y / 1024 * 1.6 - 0.8), int(bet["amount"]))
	var direct := is_instance_valid(_table_view)
	var vb := _open_panel("ルーレット", Vector2(780, 188 if direct else 620), not direct)
	vb.add_theme_constant_override("separation", 6)
	if direct:
		_roulette_touch_controls(vb)
	else:
		# bet-type mode row
		var mrow := HBoxContainer.new()
		mrow.add_theme_constant_override("separation", 6)
		for mode_pair in [["straight", "ストレート"], ["split", "スプリット"], ["street", "ストリート"], ["corner", "コーナー"], ["sixline", "ライン"]]:
			var mb := _mk_button(mode_pair[1], CpUi.YELLOW if _roul_mode == mode_pair[0] else CpUi.CYAN, 108)
			var mv: String = mode_pair[0]
			mb.pressed.connect(func() -> void:
				_roul_mode = mv
				_roul_first = -1
				_render_roulette())
			mrow.add_child(mb)
		vb.add_child(mrow)
		# number grid: [0] + 12x3 + column bets
		var grid_row := HBoxContainer.new()
		grid_row.add_theme_constant_override("separation", 4)
		var zero := _num_button(0)
		zero.custom_minimum_size = Vector2(42, 146)
		grid_row.add_child(zero)
		var grid := GridContainer.new()
		grid.columns = 12
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		for row in range(3):
			for col in range(12):
				grid.add_child(_num_button(col * 3 + row + 1))
		grid_row.add_child(grid)
		var colbox := VBoxContainer.new()
		colbox.add_theme_constant_override("separation", 4)
		for ci in [2, 1, 0]:
			var cb := _mk_button("2:1", CpUi.CYAN, 52)
			cb.custom_minimum_size = Vector2(52, 46)
			var civ: int = ci
			cb.pressed.connect(func() -> void: _roul_add(ROL.column(civ)))
			colbox.add_child(cb)
		grid_row.add_child(colbox)
		vb.add_child(grid_row)
		# dozens + even-money
		var drow2 := HBoxContainer.new()
		drow2.add_theme_constant_override("separation", 4)
		for di2 in range(3):
			var db2 := _mk_button(["1st 12", "2nd 12", "3rd 12"][di2], CpUi.CYAN, 120)
			var dv: int = di2
			db2.pressed.connect(func() -> void: _roul_add(ROL.dozen(dv)))
			drow2.add_child(db2)
		vb.add_child(drow2)
		var erow := HBoxContainer.new()
		erow.add_theme_constant_override("separation", 4)
		var evens: Array = [["1-18", ROL.low()], ["EVEN", ROL.even()], ["RED", ROL.red()], ["BLACK", ROL.black()], ["ODD", ROL.odd()], ["19-36", ROL.high()]]
		for ep in evens:
			var eb := _mk_button(String(ep[0]), CpUi.CYAN, 104)
			var ev: Dictionary = ep[1]
			eb.pressed.connect(func() -> void: _roul_add(ev))
			erow.add_child(eb)
		vb.add_child(erow)
		# denom row
		var denrow := HBoxContainer.new()
		denrow.add_theme_constant_override("separation", 6)
		denrow.add_child(_mk_label("チップ:", 20, CpUi.ICY))
		for d in [25, 100, 500, 1000, 5000]:
			var db3 := _mk_button(str(d), CpUi.YELLOW if _roul_denom == d else CpUi.CYAN_DIM, 84)
			var dvv: int = d
			db3.pressed.connect(func() -> void:
				_roul_denom = dvv
				_render_roulette())
			denrow.add_child(db3)
		vb.add_child(denrow)
		# summary + actions
		var parts: Array = []
		for b in _roul_bets:
			parts.append("%s:%d" % [String(b["label"]), int(b["amount"])])
		vb.add_child(_mk_label("ベット: %s" % ("、".join(parts) if not parts.is_empty() else "なし"), 19, CpUi.ICY))
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 8)
	arow.add_child(_mk_label("合計 %d" % _roul_total(), 24, GOLD))
	var clr := _mk_button("クリア", CpUi.CYAN_DIM, 100)
	clr.pressed.connect(func() -> void:
		_roul_bets.clear()
		_render_roulette())
	arow.add_child(clr)
	var rep := _mk_button("リピート", CpUi.CYAN, 110)
	rep.pressed.connect(func() -> void:
		if _roul_last.is_empty():
			_toast("前回のベットがない")
			return
		var tot: int = 0
		for b in _roul_last:
			tot += int(b["amount"])
		if tot > _chips():
			_toast("チップが足りない")
			return
		_roul_bets.clear()
		for b in _roul_last:
			_roul_bets.append((b as Dictionary).duplicate())
		_render_roulette())
	arow.add_child(rep)
	var spin := _mk_button("SPIN", CpUi.YELLOW, 120)
	spin.pressed.connect(_roul_spin)
	arow.add_child(spin)
	var leave := _mk_button("離席", CpUi.RED, 100)
	leave.pressed.connect(_unseat)
	arow.add_child(leave)
	var action_parent: VBoxContainer = vb if direct else vb.get_meta("actions_parent")
	action_parent.add_child(arow)
	_refresh_bal(vb)

func _make_wheel_click() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var samples := PackedByteArray()
	samples.resize(1800)
	for i in range(900):
		var t := float(i) / wave.mix_rate
		var strike := (sin(t * TAU * 1460.0) + 0.46 * sin(t * TAU * 2780.0)) * exp(-t * 155.0)
		samples.encode_s16(i * 2, int(strike * 12000.0))
	wave.data = samples
	return wave

func _roul_spin() -> void:
	var total: int = _roul_total()
	if total < int(_seated["min_bet"]):
		_toast("ミニマムベットは %d チップ" % int(_seated["min_bet"]))
		return
	if total > _chips():
		_toast("チップが足りない")
		return
	if not _seated.has("wheel"):
		_toast("ホイールが見つからない")
		return
	_main.set("chips", _chips() - total)
	_track_bet(total)
	_roul_last.clear()
	for b in _roul_bets:
		_roul_last.append((b as Dictionary).duplicate())
	var winfo: Dictionary = _seated["wheel"]
	var pivot: Node3D = winfo["pivot"]
	var w0: float = pivot.rotation.y
	var w1: float = w0 + 4.0 * TAU + _rng.randf() * TAU
	var a0: float = _rng.randf() * TAU
	# Independent spin phase and ball travel. Resolve the number from the
	# final wheel-local ball angle, after the ball has crossed the rim.
	# The ball moves clockwise in wheel-local coordinates. Choose the
	# first pocket it can reach after the randomized travel distance.
	var travel_end := a0 - (7.0 * TAU + _rng.randf() * TAU)
	var a1 := floorf(travel_end / Wheel.STEP) * Wheel.STEP
	var hops: Array[Vector2] = []
	var bump_time := _rng.randf_range(0.58, 0.65)
	while bump_time < 0.94:
		hops.append(Vector2(bump_time, _rng.randf_range(0.018, 0.056) * (1.0 - bump_time) / 0.38))
		bump_time += _rng.randf_range(0.045, 0.095)
	_spin = {"pivot": pivot, "t": 0.0, "dur": 5.4,
		"w0": w0, "w1": w1, "a0": a0, "a1": a1, "hops": hops, "next_hop": 0}
	_roulette_landed_pocket = -1
	_ball.visible = true
	if is_instance_valid(_table_view):
		_table_view.focus_wheel(winfo["center"])
	_close_panel()
	_show_banner("Rien ne va plus — 回転中…", 2.0)

func _tick_spin(delta: float) -> void:
	var pivot: Node3D = _spin["pivot"]
	_spin["t"] = float(_spin["t"]) + delta
	var u: float = clampf(float(_spin["t"]) / float(_spin["dur"]), 0.0, 1.0)
	pivot.rotation.y = lerpf(float(_spin["w0"]), float(_spin["w1"]), 1.0 - pow(1.0 - u, 3.0))
	var a0: float = float(_spin["a0"])
	var a1: float = float(_spin["a1"])
	var angle := lerpf(a1, a0, pow(1.0 - u, 2.45))
	var drop := smoothstep(0.54, 0.965, u)
	var radius := lerpf(0.373, Wheel.POCKET_RADIUS, drop)
	var height := lerpf(0.152, Wheel.POCKET_HEIGHT + Wheel.BALL_RADIUS, drop)
	var hops: Array = _spin["hops"]
	var bounce := 0.0
	for hop in hops:
		var phase := (u - float(hop.x)) / 0.052
		if phase >= 0.0 and phase <= 1.0:
			bounce += sin(phase * PI) * float(hop.y)
	var next: int = _spin["next_hop"]
	if next < hops.size() and u >= float(hops[next].x):
		if _wheel_rattle != null and delta < 0.1:
			_wheel_rattle.pitch_scale = 1.1 - 0.25 * u + 0.13 * sin(next * 2.4)
			_wheel_rattle.play()
		_spin["next_hop"] = next + 1
	var world_point := pivot.to_global(Vector3(cos(angle) * (radius + bounce * 0.33),
		height + bounce, sin(angle) * (radius + bounce * 0.33)))
	_ball.global_position = world_point
	if u >= 1.0:
		var pocket := Wheel.result_at(pivot, _ball.global_position)
		_roulette_landed_pocket = pocket
		_spin.clear()
		var res: Dictionary = ROL.settle(_roul_bets, pocket)
		var ret: int = int(res["total_return"])
		if ret > 0:
			_main.set("chips", _chips() + ret)
			_track_return(ret)
		var cname: String = "緑" if pocket == 0 else ("赤" if ROL.color_of(pocket) == 1 else "黒")
		var net: int = ret - int(res["total_bet"])
		_roul_result = "結果: %d（%s） — 戻し %d（損益 %+d）" % [pocket, cname, ret, net]
		_show_banner(_roul_result, 3.4)
		_roul_bets.clear()
		_roulette_result_hold = 1.8

# --- poker (Texas hold'em vs CPU) -------------------------------------------

const PK_NAMES: Array = [["ミカ", 1], ["レン", 0], ["ゴウ", 2], ["サラ", 0], ["ジン", 1]]
var _pk_last_action: Dictionary = {}
var _pk_msg: String = ""
var _pk_raise_to: int = 0

func _open_poker() -> void:
	_main.set("chips", _chips() - 2500)
	_track_bet(0)  # buy-in is a transfer, not a bet
	var players: Array = []
	players.append({"name": "YOU", "stack": 2500, "is_cpu": false, "personality": 2})
	for np in PK_NAMES:
		players.append({"name": String(np[0]), "stack": 2500, "is_cpu": true, "personality": int(np[1])})
	_pk = PKL.Game.new()
	_pk.call("setup", players, _rng.randi() % 6, _rng)
	_pk_last_action.clear()
	_pk_msg = "バイイン 2,500 — ハンド開始"
	_pk.call("start_hand")
	_pk_phase = "play"
	_pk_wait = 0.6
	_render_poker()

func _pk_players() -> Array:
	return _pk.get("players")

func _poker_step() -> void:
	if _pk == null or _pk_phase != "play":
		return
	if bool(_pk.call("is_hand_over")):
		_poker_finish_hand()
		return
	var actor: int = int(_pk.call("current_actor"))
	if actor < 0:
		_render_poker()
		return
	if actor == 0:
		_render_poker()
		return
	var dec: Dictionary = PKL.ai_decide(_pk, actor)
	var act: String = String(dec.get("action", "fold"))
	var amt: int = int(dec.get("amount", 0))
	_pk.call("apply_action", actor, act, amt)
	_pk_last_action[actor] = _pk_action_text(act, amt)
	_pk_msg = "%s: %s" % [String(_pk_players()[actor]["name"]), _pk_last_action[actor]]
	if bool(_pk.call("is_hand_over")):
		_poker_finish_hand()
		return
	_render_poker()

func _pk_action_text(act: String, amt: int) -> String:
	match act:
		"fold":
			return "フォールド"
		"check":
			return "チェック"
		"call":
			return "コール"
		"bet":
			return "ベット %d" % amt
		"raise":
			return "レイズ %d" % amt
		"allin":
			return "オールイン！"
	return act

func _poker_finish_hand() -> void:
	var res: Dictionary = _pk.call("showdown")
	var payouts: Dictionary = res.get("payouts", {})
	var lines: Array = []
	for seat in payouts:
		if int(payouts[seat]) > 0:
			lines.append("%s +%d" % [String(_pk_players()[int(seat)]["name"]), int(payouts[seat])])
	_pk_msg = "ショーダウン: " + ("、".join(lines) if not lines.is_empty() else "配当なし")
	_pk_phase = "showdown"
	_pk_show_t = 4.0
	_render_poker()

func _poker_next_hand_or_rebuy() -> void:
	if _pk == null:
		return
	var stack: int = _pk_player_stack()
	if stack < 500:
		_pk_phase = "rebuy"
		_render_poker()
		return
	_pk_last_action.clear()
	_pk.set("button", (int(_pk.get("button")) + 1) % 6)
	_pk.call("start_hand")
	_pk_phase = "play"
	_pk_wait = 0.6
	_pk_msg = "新しいハンド"
	_render_poker()

func _poker_player_act(act: String, amt: int = 0) -> void:
	if _pk == null or _pk_phase != "play":
		return
	if int(_pk.call("current_actor")) != 0:
		return
	if act == "raise":
		# with no bet yet this street the action is a "bet"
		var cur_bet: int = 0
		for p in _pk_players():
			cur_bet = maxi(cur_bet, int(p.get("committed_street", 0)))
		if cur_bet == 0:
			act = "bet"
	_pk.call("apply_action", 0, act, amt)
	_pk_last_action[0] = _pk_action_text(act, amt)
	_pk_wait = 0.55
	if bool(_pk.call("is_hand_over")):
		_poker_finish_hand()
		return
	_render_poker()

func _poker_card_group(title: String, cards: Array, slots: int) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_child(_mk_label(title, 21, CpUi.CYAN))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	group.add_child(row)
	for i in range(slots):
		if i < cards.size():
			row.add_child(_card_rect(int(cards[i]), false, 56))
		else:
			var slot := ColorRect.new()
			slot.color = Color(0.12, 0.24, 0.29, 0.7)
			slot.custom_minimum_size = Vector2(56, 56 * 88.0 / 63.0)
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(slot)
	return group

func _render_poker() -> void:
	if _pk == null:
		return
	var vb := _open_panel("テキサスホールデム", Vector2(840, 560), true)
	vb.add_theme_constant_override("separation", 6)
	var players: Array = _pk_players()
	var me: Dictionary = players[0]
	var board: Array = _pk.get("board")
	var actor := int(_pk.call("current_actor")) if _pk_phase == "play" else -1
	var my_turn := actor == 0 and not bool(_pk.call("is_hand_over"))
	var legal: Dictionary = _pk.call("legal_actions") if my_turn else {}
	var can_check := bool(legal.get("can_check", false))
	var call_amount := int(legal.get("call_amount", 0))

	var overview := HBoxContainer.new()
	var street: String = _pk.get("street")
	for phase in [["preflop", "プリフロップ"], ["flop", "フロップ"], ["turn", "ターン"], ["river", "リバー"], ["showdown", "決着"]]:
		var active: bool = street == phase[0]
		var step := _mk_label(("● " if active else "") + phase[1], 17, GOLD if active else CpUi.ICY)
		overview.add_child(step)
	vb.add_child(overview)

	var cards_row := HBoxContainer.new()
	cards_row.name = "PokerCards"
	cards_row.add_child(_poker_card_group("場のカード", board, 5))
	var player_cards: Array = me.get("cards", [])
	cards_row.add_child(_poker_card_group("自分の手札", player_cards, 2))
	var amounts := VBoxContainer.new()
	amounts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amounts.add_child(_mk_label("ポット  %d" % int(_pk.call("pot_total")), 23, GOLD))
	amounts.add_child(_mk_label("手元  %d" % int(me["stack"]), 21, CpUi.ICY))
	amounts.add_child(_mk_label("ブラインド 25 / 50", 16, CpUi.ICY))
	cards_row.add_child(amounts)
	vb.add_child(cards_row)
	if board.size() >= 3 and player_cards.size() == 2 and not bool(me["folded"]):
		vb.add_child(_mk_label("今の役  " + PKL.hand_name(PKL.evaluate(player_cards + board)), 21, GOLD))

	var opponents := HBoxContainer.new()
	opponents.add_theme_constant_override("separation", 8)
	vb.add_child(opponents)
	for seat in range(1, players.size()):
		var p: Dictionary = players[seat]
		var group := VBoxContainer.new()
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opponents.add_child(group)
		var folded := bool(p["folded"])
		var state := String(_pk_last_action.get(seat, ""))
		if folded:
			state = "フォールド"
		elif bool(p["allin"]):
			state = "オールイン"
		var accent := GOLD if seat == actor else CpUi.ICY
		group.add_child(_mk_label(("▶ " if seat == actor else "") + String(p["name"]), 17, accent))
		group.add_child(_mk_label("%d  %s" % [int(p["stack"]), state], 16, accent))
		if _pk_phase == "showdown" and not folded:
			var revealed := HBoxContainer.new()
			group.add_child(revealed)
			for card in p["cards"]:
				revealed.add_child(_card_rect(int(card), false, 33))

	var status := _pk_msg
	if my_turn:
		status = "あなたの番  ·  追加なしで続けられます" if can_check else "あなたの番  ·  続けるには %d チップ" % call_amount
	elif actor > 0:
		status = "%s の番  ·  %s" % [players[actor]["name"], _pk_msg]
	var turn_label := _mk_label(status, 20, GOLD if my_turn else CpUi.ICY)
	turn_label.name = "PokerTurn"
	var footer := vb.get_meta("actions_parent") as VBoxContainer
	footer.add_child(turn_label)
	var arow := HBoxContainer.new()
	arow.name = "PokerActions"
	arow.add_theme_constant_override("separation", 8)
	footer.add_child(arow)
	if _pk_phase == "rebuy":
		var cost: int = 2500 - int(me["stack"])
		arow.add_child(_mk_label("スタック不足 — リバイ（%d チップで 2,500 に補充）？" % cost, 21, PINK))
		var rb := _mk_button("リバイ", CpUi.YELLOW, 120)
		rb.disabled = _chips() < cost
		rb.pressed.connect(func() -> void:
			_main.set("chips", _chips() - cost)
			me["stack"] = 2500
			_pk_last_action.clear()
			_pk.set("button", (int(_pk.get("button")) + 1) % 6)
			_pk.call("start_hand")
			_pk_phase = "play"
			_pk_wait = 0.6
			_pk_msg = "リバイ完了 — 新しいハンド"
			_render_poker())
		arow.add_child(rb)
	elif my_turn:
		var fold := _mk_button("フォールド", CpUi.RED, 110)
		fold.pressed.connect(func() -> void: _poker_player_act("fold"))
		arow.add_child(fold)
		if can_check:
			var chk := _mk_button("チェック", CpUi.CYAN, 110)
			chk.pressed.connect(func() -> void: _poker_player_act("check"))
			arow.add_child(chk)
		else:
			var callb := _mk_button("コール +%d" % call_amount, CpUi.YELLOW, 130)
			callb.pressed.connect(func() -> void: _poker_player_act("call"))
			arow.add_child(callb)
		var min_to: int = int(legal.get("min_raise_to", 0))
		var max_to: int = int(legal.get("max_raise_to", 0))
		if max_to > min_to:
			if _pk_raise_to < min_to or _pk_raise_to > max_to:
				_pk_raise_to = min_to
			var slider := HSlider.new()
			slider.min_value = min_to
			slider.max_value = max_to
			slider.step = 25
			slider.value = _pk_raise_to
			slider.custom_minimum_size = Vector2(300, 40)
			slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var amt_label := _mk_label("このラウンドの合計 %d（追加 %d）" % [_pk_raise_to, _pk_raise_to - int(me["committed_street"])], 20, GOLD)
			amt_label.autowrap_mode = TextServer.AUTOWRAP_OFF
			slider.value_changed.connect(func(v: float) -> void:
				_pk_raise_to = int(v)
				amt_label.text = "このラウンドの合計 %d（追加 %d）" % [_pk_raise_to, _pk_raise_to - int(me["committed_street"])])
			var srow := HBoxContainer.new()
			srow.add_theme_constant_override("separation", 8)
			srow.add_child(slider)
			srow.add_child(amt_label)
			footer.add_child(srow)
			footer.move_child(srow, arow.get_index())
			var raiseb := _mk_button("レイズ", CpUi.YELLOW, 110)
			raiseb.pressed.connect(func() -> void: _poker_player_act("raise", _pk_raise_to))
			arow.add_child(raiseb)
		var allin := _mk_button("オールイン", CpUi.RED, 110)
		allin.pressed.connect(func() -> void: _poker_player_act("allin"))
		arow.add_child(allin)
	var leave := _mk_button("離席", CpUi.RED, 100)
	leave.pressed.connect(func() -> void:
		if _pk_phase == "play" and not bool(me.get("folded", false)) and not bool(_pk.call("is_hand_over")):
			_pk.call("apply_action", 0, "fold", 0)
		var back: int = _pk_player_stack()
		_main.set("chips", _chips() + back)
		_toast("ポーカー離席 — スタック %d をチップに戻した" % back)
		_unseat())
	arow.add_child(leave)
	_refresh_bal(vb)

