extends CanvasLayer
## HUD for NEON CITY 2099: stats, minimap + big map, mission/prompt/toast,
## touch controls (stick, ACT/JUMP/DASH, drive pedals), panels, rotate notice.

const SafeArea := preload("res://ui_safe_area.gd")
const JoystickScene := preload("res://joystick.gd")
const MinimapScene := preload("res://minimap.gd")

var main: Node
var player: Node

var hp_bar: ProgressBar
var hp_label: Label
var money_label: Label
var wanted_label: Label
var clock_label: Label
var mission_label: Label
var center_label: Label
var prompt_label: Label
var toast_label: Label
var minimap: Control
var bigmap: Control
var big_map_open: bool = false

var joystick: Control
var touch_root: Control
var touch_buttons: Dictionary = {}
var touch_mode: bool = false
var _gas: bool = false
var _brk: bool = false

var _game_hud: Control
var _safe_rect := Rect2()
var _title_safe: MarginContainer
var _settings_center: CenterContainer
var _settings_button: Button
var _settings: ColorRect
var _settings_code: LineEdit
var _settings_apply: Button
var _settings_status: Label
var _settings_return_mouse: Input.MouseMode
var panel: Control
var _title_menu: VBoxContainer
var _title_details: PanelContainer
var _details_title: Label
var _details_text: Label
var _details_scroll: ScrollContainer
var _details_back: Button
var _credits := ""
var panel_button: Button
var rotate_notice: ColorRect
var rotate_label: Label

var look_pointer_id: int = -2
var look_dragging: bool = false
var _look_last_pos: Vector2 = Vector2.ZERO
var _look_accum: Vector2 = Vector2.ZERO
var _center_t: float = 0.0
var _toast_t: float = 0.0

func _mk_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

var _latin: Font

func build(font: Font, latin: Font = null) -> void:
	_latin = latin
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	_game_hud = root
	root.process_mode = Node.PROCESS_MODE_PAUSABLE
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	if font != null:
		var theme := Theme.new()
		theme.default_font = font
		theme.default_font_size = 18
		root.theme = theme
	add_child(root)
	# Stats (Cyberpunk-style: icy text, segmented HP bar that
	# floods red when low, Rajdhani for Latin/digits).
	hp_label = _mk_label("HP 100", 16, CpUi.ICY)
	hp_label.position = Vector2(16, 10)
	root.add_child(hp_label)
	hp_bar = ProgressBar.new()
	hp_bar.min_value = 0
	hp_bar.max_value = 100
	hp_bar.value = 100
	hp_bar.show_percentage = false
	hp_bar.position = Vector2(102, 11)
	hp_bar.size = Vector2(170, 17)
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bar.add_theme_stylebox_override("background",
		CpUi.style(Vector2i(170, 17), Color(0.01, 0.03, 0.05, 0.85), CpUi.CYAN_DIM, 5.0, 1.5, CpUi.C_DIAG, Color(0, 0, 0, 0), 10))
	_hp_fill_ok = CpUi.style(Vector2i(170, 17), Color(0.05, 0.85, 0.9, 0.95), Color(0.05, 0.85, 0.9, 0.95), 5.0, 1.0, CpUi.C_DIAG, Color(0, 0, 0, 0), 10)
	_hp_fill_low = CpUi.style(Vector2i(170, 17), CpUi.RED, CpUi.RED, 5.0, 1.0, CpUi.C_DIAG, Color(0, 0, 0, 0), 10)
	hp_bar.add_theme_stylebox_override("fill", _hp_fill_ok)
	root.add_child(hp_bar)
	money_label = _mk_label("€$ 0   |   CHIP 0", 22, CpUi.YELLOW)
	money_label.position = Vector2(16, 34)
	root.add_child(money_label)
	wanted_label = _mk_label("", 22, CpUi.RED)
	wanted_label.position = Vector2(16, 62)
	root.add_child(wanted_label)
	clock_label = _mk_label("21:00", 17, CpUi.ICY)
	clock_label.position = Vector2(284, 10)
	root.add_child(clock_label)
	if _latin != null:
		for l in [hp_label, money_label, clock_label]:
			l.add_theme_font_override("font", _latin)
	mission_label = _mk_label("", 18, CpUi.ICY)
	mission_label.position = Vector2(16, 92)
	mission_label.size = Vector2(560, 54)
	mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(mission_label)
	# Minimap.
	minimap = MinimapScene.new()
	minimap.size = Vector2(176, 176)
	root.add_child(minimap)
	bigmap = MinimapScene.new()
	bigmap.size = Vector2(520, 520)
	bigmap.visible = false
	root.add_child(bigmap)
	# Center / prompt / toast.
	center_label = _mk_label("", 30, CpUi.YELLOW)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(center_label)
	toast_label = _mk_label("", 20, Color(0.62, 0.95, 1.0))
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(toast_label)
	prompt_label = _mk_label("", 20, Color(1, 1, 1))
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(prompt_label)
	# Touch UI.
	touch_root = Control.new()
	touch_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch_root.visible = false
	root.add_child(touch_root)
	joystick = JoystickScene.new()
	touch_root.add_child(joystick)
	_mk_touch_button("ACT", "ACT")
	_mk_touch_button("JUMP", "JUMP")
	_mk_touch_button("DASH", "DASH")
	_mk_touch_button("GAS", "GAS")
	_mk_touch_button("BRK", "BRK")
	_mk_touch_button("MAP", "MAP")
	_mk_touch_button("ITEM", "ITEM")
	touch_buttons["ACT"].pressed.connect(func() -> void: main.call("interact"))
	touch_buttons["JUMP"].button_down.connect(func() -> void:
		if player.get("in_car") != null:
			main.call("toggle_flight")
		else:
			player.call("queue_jump"))
	touch_buttons["DASH"].button_down.connect(func() -> void: player.set("touch_dashing", true))
	touch_buttons["DASH"].button_up.connect(func() -> void: player.set("touch_dashing", false))
	touch_buttons["GAS"].button_down.connect(func() -> void: _gas = true)
	touch_buttons["GAS"].button_up.connect(func() -> void: _gas = false)
	touch_buttons["BRK"].button_down.connect(func() -> void: _brk = true)
	touch_buttons["BRK"].button_up.connect(func() -> void: _brk = false)
	touch_buttons["MAP"].pressed.connect(func() -> void: _toggle_big_map())
	touch_buttons["ITEM"].pressed.connect(func() -> void: main.call("use_item"))
	# Rotate notice.
	rotate_notice = ColorRect.new()
	rotate_notice.color = Color(0, 0, 0, 0.62)
	rotate_notice.set_anchors_preset(Control.PRESET_FULL_RECT)
	rotate_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rotate_notice.visible = false
	root.add_child(rotate_notice)
	rotate_label = _mk_label("デバイスを横向きにしてください", 26, Color(1, 1, 1))
	rotate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(rotate_label)
	_settings_button = _title_button("設定", false)
	_settings_button.custom_minimum_size = Vector2(92, 44)
	_settings_button.focus_mode = Control.FOCUS_NONE
	_settings_button.pressed.connect(_toggle_settings)
	root.add_child(_settings_button)
	_build_title(root.theme)
	_build_settings(root.theme)
	minimap.visible = main.show_minimap
	get_viewport().size_changed.connect(_layout)
	_layout()

func _mk_touch_button(id: String, text: String) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(74, 74)
	b.size = Vector2(74, 74)
	b.focus_mode = Control.FOCUS_NONE
	# ACT is the primary action: signature yellow rim. The rest
	# are cyan data buttons. Pressed floods the rim colour in.
	var rim: Color = CpUi.YELLOW if id == "ACT" else CpUi.CYAN
	var styles: Dictionary = CpUi.touch_styles(rim)
	b.add_theme_stylebox_override("normal", styles["normal"])
	b.add_theme_stylebox_override("hover", styles["hover"])
	b.add_theme_stylebox_override("pressed", styles["pressed"])
	b.add_theme_stylebox_override("disabled", styles["disabled"])
	b.add_theme_color_override("font_color", rim if id == "ACT" else CpUi.ICY)
	b.add_theme_color_override("font_hover_color", rim if id == "ACT" else CpUi.ICY)
	b.add_theme_color_override("font_pressed_color", Color(0.02, 0.04, 0.05))
	b.add_theme_font_size_override("font_size", 16)
	if _latin != null:
		b.add_theme_font_override("font", _latin)
	# Tactile pop: shrink slightly while held.
	b.pivot_offset = Vector2(37, 37)
	b.button_down.connect(func() -> void: b.scale = Vector2(0.92, 0.92))
	b.button_up.connect(func() -> void: b.scale = Vector2.ONE)
	touch_root.add_child(b)
	touch_buttons[id] = b

func _title_button(caption: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(136, 56)
	button.add_theme_font_size_override("font_size", 23 if primary else 19)
	var background := CpUi.CYAN if primary else Color(0.035, 0.08, 0.12)
	var ink := CpUi.INK_SOLID if primary else CpUi.ICY
	for state in ["normal", "hover", "pressed"]:
		var fill := background if state == "normal" else background.lightened(0.15)
		button.add_theme_stylebox_override(state, CpUi.style(Vector2i(180, 56), fill, CpUi.CYAN, 9.0, 1.5))
	button.add_theme_stylebox_override("focus", CpUi.style(Vector2i(180, 56), Color.TRANSPARENT, Color.WHITE, 9.0, 3.0))
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(role, ink)
	return button

func _build_title(theme: Theme) -> void:
	panel = Control.new()
	panel.name = "TitleScreen"
	panel.theme = theme
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var photo := TextureRect.new()
	photo.texture = preload("res://assets/branding/title_city.jpg")
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shading := TextureRect.new()
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.46, 0.82, 1.0])
	gradient.colors = PackedColorArray([Color(0.018, 0.034, 0.062, 1.0),
		Color(0.018, 0.034, 0.062, 0.91), Color(0.018, 0.034, 0.062, 0.25), Color(0.018, 0.034, 0.062, 0.42)])
	var tint := GradientTexture2D.new()
	tint.gradient = gradient
	tint.fill_to = Vector2.RIGHT
	shading.texture = tint
	shading.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(shading)
	shading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var safe := MarginContainer.new()
	_title_safe = safe
	panel.add_child(safe)
	safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		safe.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		safe.add_theme_constant_override("margin_" + side, 30)
	_title_menu = VBoxContainer.new()
	_title_menu.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title_menu.add_theme_constant_override("separation", 14)
	safe.add_child(_title_menu)
	var wordmark := _mk_label("NEON CITY", 74, CpUi.ICY)
	var year := _mk_label("2099", 96, CpUi.CYAN)
	for label in [wordmark, year]:
		if _latin != null:
			label.add_theme_font_override("font", _latin)
		_title_menu.add_child(label)
	panel_button = _title_button("スタート", true)
	panel_button.custom_minimum_size.x = 326
	panel_button.pressed.connect(func() -> void: main.call("on_panel_button"))
	_title_menu.add_child(panel_button)
	var links := HBoxContainer.new()
	links.add_theme_constant_override("separation", 12)
	_title_menu.add_child(links)
	var help := _title_button("操作方法", false)
	var credits := _title_button("クレジット", false)
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credits.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	links.add_child(help)
	links.add_child(credits)
	help.pressed.connect(func() -> void: _show_title_details("操作方法", _control_guide()))
	credits.pressed.connect(func() -> void: _show_title_details("クレジット", _credits))

	_title_details = PanelContainer.new()
	_title_details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_details.add_theme_stylebox_override("panel",
		CpUi.style(Vector2i(780, 380), CpUi.INK_SOLID, CpUi.CYAN, 16.0, 2.0))
	safe.add_child(_title_details)
	var sections := VBoxContainer.new()
	sections.add_theme_constant_override("separation", 16)
	_title_details.add_child(sections)
	_details_title = _mk_label("", 30, CpUi.ICY)
	sections.add_child(_details_title)
	_details_scroll = ScrollContainer.new()
	_details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sections.add_child(_details_scroll)
	_details_text = _mk_label("", 20, CpUi.ICY)
	_details_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details_scroll.add_child(_details_text)
	_details_back = _title_button("戻る", false)
	sections.add_child(_details_back)
	_details_back.pressed.connect(func() -> void:
		_title_details.hide()
		_title_menu.show()
		panel_button.grab_focus())
	_title_details.hide()

func _build_settings(theme: Theme) -> void:
	_settings = ColorRect.new()
	_settings.theme = theme
	_settings.color = Color(0.005, 0.014, 0.023, 0.85)
	_settings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_settings)
	var center := CenterContainer.new()
	_settings_center = center
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 670
	card.add_theme_stylebox_override("panel",
		CpUi.style(Vector2i(670, 430), CpUi.INK_SOLID, CpUi.CYAN, 16.0, 2.0))
	center.add_child(card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	card.add_child(rows)
	rows.add_child(_mk_label("設定", 30, CpUi.CYAN))

	var map_toggle := CheckButton.new()
	map_toggle.text = "ミニマップを表示"
	map_toggle.button_pressed = main.show_minimap
	map_toggle.toggled.connect(func(enabled: bool) -> void:
		main.show_minimap = enabled
		minimap.visible = enabled
		main.save_game())
	rows.add_child(map_toggle)

	var sensitivity := HBoxContainer.new()
	rows.add_child(sensitivity)
	var caption := _mk_label("タッチ／ドラッグ視点", 20, CpUi.ICY)
	sensitivity.add_child(caption)
	var slider := HSlider.new()
	slider.min_value = 0.5
	slider.max_value = 2.0
	slider.step = 0.1
	slider.value = main.touch_look_sensitivity
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sensitivity.add_child(slider)
	var value := _mk_label("%.1f倍" % slider.value, 20, CpUi.ICY)
	value.custom_minimum_size.x = 76
	sensitivity.add_child(value)
	slider.value_changed.connect(func(multiplier: float) -> void:
		main.touch_look_sensitivity = multiplier
		value.text = "%.1f倍" % multiplier)

	rows.add_child(HSeparator.new())
	rows.add_child(_mk_label("テスト用チートコード", 24, CpUi.CYAN))
	rows.add_child(_mk_label("コードを入力するか、下の一覧から選べます。", 17, CpUi.ICY))
	var entry := HBoxContainer.new()
	rows.add_child(entry)
	_settings_code = LineEdit.new()
	_settings_code.placeholder_text = "例  POKER2500"
	_settings_code.max_length = 32
	_settings_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_code.text_submitted.connect(_apply_settings_code)
	entry.add_child(_settings_code)
	_settings_apply = _title_button("適用", false)
	_settings_apply.pressed.connect(func() -> void: _apply_settings_code(_settings_code.text))
	entry.add_child(_settings_apply)
	var codes := HBoxContainer.new()
	rows.add_child(codes)
	for preset in [["POKER2500", "ポーカー資金"], ["NEONCASH", "所持金"], ["FULLHP", "HP回復"]]:
		var code: String = preset[0]
		var shortcut := _title_button("%s / %s" % preset, false)
		shortcut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shortcut.pressed.connect(func() -> void:
			_settings_code.text = code
			_settings_apply.grab_focus())
		codes.add_child(shortcut)
	_settings_status = _mk_label("", 20, CpUi.ICY)
	_settings_status.custom_minimum_size.y = 26
	rows.add_child(_settings_status)
	var back := _title_button("ゲームに戻る", true)
	back.pressed.connect(_toggle_settings)
	rows.add_child(back)
	_settings.hide()

func _apply_settings_code(code: String) -> void:
	_settings_status.text = main.apply_test_code(code)
	_settings_code.release_focus()

func _toggle_settings() -> void:
	if _settings.visible:
		_settings.hide()
		get_tree().paused = false
		Input.mouse_mode = _settings_return_mouse
		main.save_game()
		return
	if not main.started or not player.input_enabled or main.casino_ui.has_open_panel():
		return
	_settings_return_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	look_pointer_id = -2
	look_dragging = false
	_look_accum = Vector2.ZERO
	joystick.call("_release")
	_gas = false
	_brk = false
	player.touch_dashing = false
	player.touch_move = Vector2.ZERO
	main.touch_drive = Vector2.ZERO
	main.touch_vertical = 0.0
	touch_root.hide()
	_settings_code.clear()
	_settings_status.text = ""
	_settings.show()
	get_tree().paused = true
	_settings_apply.grab_focus()

func _control_guide() -> String:
	return "タッチ：左スティックで移動、右側をドラッグで視点\nACT：調べる・乗降　JUMP：ジャンプ／車で飛行切替\nDASH：ダッシュ　MAP：地図　ITEM：アイテム\n飛行中はGAS／BRKで前後、左スティック上下で昇降\n\nキーボード：WASDで移動、Fで調べる・乗降、Spaceでジャンプ、Shiftでダッシュ、Rで飛行切替、Mで地図"

func _show_title_details(title: String, body: String) -> void:
	_title_menu.hide()
	_details_title.text = title
	_details_text.text = body
	_title_details.show()
	_details_scroll.scroll_vertical = 0
	_details_back.grab_focus()

func _layout() -> void:
	var full := get_viewport().get_visible_rect()
	_safe_rect = SafeArea.visible_rect(get_viewport())
	_apply_safe_layout(full)

func _apply_safe_layout(full: Rect2) -> void:
	SafeArea.fit(_game_hud, _safe_rect, full)
	SafeArea.fit(_title_safe, _safe_rect, full)
	SafeArea.fit(_settings_center, _safe_rect, full)
	var vp := _safe_rect.size
	minimap.position = Vector2(vp.x - 192, 14)
	_settings_button.position = Vector2(vp.x - 192, 194)
	bigmap.position = Vector2((vp.x - 520) * 0.5, (vp.y - 520) * 0.5)
	center_label.position = Vector2(40, vp.y * 0.3)
	center_label.size = Vector2(vp.x - 80, 44)
	toast_label.position = Vector2(40, vp.y * 0.3 + 48)
	toast_label.size = Vector2(vp.x - 80, 32)
	prompt_label.position = Vector2(40, vp.y - 120)
	prompt_label.size = Vector2(vp.x - 80, 32)
	rotate_label.position = Vector2(20, vp.y * 0.5 - 24)
	rotate_label.size = Vector2(vp.x - 40, 48)
	joystick.position = Vector2(26, vp.y - 206)
	touch_buttons["ACT"].position = Vector2(vp.x - 108, vp.y - 196)
	touch_buttons["JUMP"].position = Vector2(vp.x - 196, vp.y - 108)
	touch_buttons["DASH"].position = Vector2(vp.x - 108, vp.y - 288)
	touch_buttons["MAP"].position = Vector2(vp.x - 196, vp.y - 380)
	touch_buttons["ITEM"].position = Vector2(vp.x - 196, vp.y - 288)
	touch_buttons["GAS"].position = Vector2(vp.x - 108, vp.y - 196)
	touch_buttons["BRK"].position = Vector2(vp.x - 196, vp.y - 196)
	_details_scroll.custom_minimum_size.y = minf(275.0, vp.y * 0.43)

func _toggle_big_map() -> void:
	big_map_open = not big_map_open
	bigmap.visible = big_map_open

func show_title(credits: String) -> void:
	_credits = "開発　中田海斗\n\n3Dモデル（Sketchfab）\n" + credits
	_game_hud.hide()
	panel.show()
	panel_button.grab_focus()

func hide_panel() -> void:
	panel.hide()
	_game_hud.show()

var _hp_fill_ok: StyleBox
var _hp_fill_low: StyleBox

func set_stats(hp: float, money: int, wanted: int, clock_str: String, chips: int = 0) -> void:
	hp_bar.value = hp
	hp_label.text = "HP %d" % int(hp)
	hp_bar.add_theme_stylebox_override("fill", _hp_fill_low if hp < 30.0 else _hp_fill_ok)
	money_label.text = "€$ %d   |   CHIP %d" % [money, chips]
	wanted_label.text = "★".repeat(wanted) if wanted > 0 else ""
	clock_label.text = clock_str

func set_mission(text: String) -> void:
	mission_label.text = text

var _item_count: int = 0

func set_item_count(n: int) -> void:
	_item_count = n

func set_prompt(text: String) -> void:
	prompt_label.text = text

func show_center_message(text: String) -> void:
	center_label.text = text
	_center_t = 2.6

func toast(text: String) -> void:
	toast_label.text = text
	_toast_t = 3.2

func _process(delta: float) -> void:
	if OS.has_feature("ios") and is_instance_valid(_game_hud):
		var safe := SafeArea.visible_rect(get_viewport())
		if not safe.is_equal_approx(_safe_rect):
			_safe_rect = safe
			_apply_safe_layout(get_viewport().get_visible_rect())
	if player == null or get_tree().paused:
		return
	# Apply batched touch-look once per frame (see _input): this keeps
	# the camera steady even when drag events arrive in bursts.
	if _look_accum != Vector2.ZERO:
		_apply_look(_look_accum)
		_look_accum = Vector2.ZERO
	if _center_t > 0.0:
		_center_t -= delta
		if _center_t <= 0.0:
			center_label.text = ""
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			toast_label.text = ""
	var vsize: Vector2 = get_viewport().get_visible_rect().size
	var portrait: bool = vsize.y > vsize.x
	rotate_notice.visible = portrait
	rotate_label.visible = portrait
	# Touch visibility: real touch devices, or after the first touch.
	touch_root.visible = touch_mode or DisplayServer.is_touchscreen_available()
	if touch_root.visible:
		player.set("touch_move", joystick.get("value"))
		var driving: bool = player.get("in_car") != null
		touch_buttons["GAS"].visible = driving
		touch_buttons["BRK"].visible = driving
		# The JUMP slot doubles as the FLY toggle while driving.
		touch_buttons["JUMP"].visible = true
		if driving:
			var car: Node = player.get("in_car")
			touch_buttons["JUMP"].text = "LAND" if bool(car.get("flying")) else "FLY"
		else:
			touch_buttons["JUMP"].text = "JUMP"
		touch_buttons["DASH"].visible = not driving
		touch_buttons["ITEM"].visible = not driving and _item_count > 0
		touch_buttons["ITEM"].text = "ITEM ×%d" % _item_count
		# ACT shares its spot with GAS; while driving, move ACT to the
		# (hidden) DASH slot so the exit button stays tappable.
		touch_buttons["ACT"].position = Vector2(_safe_rect.size.x - 108, _safe_rect.size.y - (288 if driving else 196))
		var td := Vector2(joystick.get("value").x, 0.0)
		if _gas:
			td.y = 1.0
		elif _brk:
			td.y = -1.0
		main.set("touch_drive", td)
		# Flight altitude on the stick's vertical axis (up = rise).
		main.set("touch_vertical", -float((joystick.get("value") as Vector2).y))
	minimap.set("main", main)
	bigmap.set("main", main)

func _input(event: InputEvent) -> void:
	if panel.visible:
		return
	var settings_shortcut: bool = (
		(event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE)
		or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START))
	if settings_shortcut:
		_toggle_settings()
		get_viewport().set_input_as_handled()
		return
	if _settings.visible:
		return
	if event.is_action_pressed("pad_map") and main.started and not main.casino_ui.has_open_panel():
		_toggle_big_map()
		get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_M:
			_toggle_big_map()
	if event is InputEventScreenTouch:
		touch_mode = true
		var st := event as InputEventScreenTouch
		if st.pressed and look_pointer_id == -2 and _is_look_area(st.position):
			look_pointer_id = st.index
			_look_last_pos = st.position
			_look_accum = Vector2.ZERO
		elif not st.pressed and st.index == look_pointer_id:
			look_pointer_id = -2
			_look_accum = Vector2.ZERO
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == look_pointer_id:
			# Compute the delta from absolute positions ourselves:
			# InputEventScreenDrag.relative gets noisy/spiky when two
			# fingers drag at once (and can jump on the first event),
			# which made the view wobble while running with the stick.
			var delta: Vector2 = sd.position - _look_last_pos
			_look_last_pos = sd.position
			if delta.length() > 64.0:
				delta = delta.normalized() * 64.0
			_look_accum += delta
	elif not DisplayServer.is_touchscreen_available() and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and look_pointer_id == -2 and _is_look_area(mb.position):
				look_pointer_id = -1
				look_dragging = true
			elif not mb.pressed and look_pointer_id == -1:
				look_pointer_id = -2
				look_dragging = false
	elif not DisplayServer.is_touchscreen_available() and event is InputEventMouseMotion and look_pointer_id == -1 and look_dragging:
		var mm := event as InputEventMouseMotion
		if player != null:
			_apply_look(mm.relative)

func _apply_look(rel: Vector2) -> void:
	# While driving/flying the look orbits the car's own camera rig;
	# on foot it turns the player's camera.
	if player == null:
		return
	var car: Object = player.get("in_car")
	if car != null:
		car.call("add_car_look", rel * main.touch_look_sensitivity)
	else:
		player.call("add_look_input", rel * main.touch_look_sensitivity)

func _is_look_area(pos: Vector2) -> bool:
	if panel.visible:
		return false
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if pos.x < vp.x * 0.42:
		return false
	if touch_root.visible:
		for id: String in touch_buttons.keys():
			var b: Button = touch_buttons[id] as Button
			if b.visible and b.get_global_rect().has_point(pos):
				return false
		if joystick.get_global_rect().has_point(pos):
			return false
	return true

