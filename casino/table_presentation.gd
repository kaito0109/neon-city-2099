extends Node3D
## Props belong to the occupied table and are rebuilt from the betting state.

var camera: Camera3D
var cards: Dictionary = {}
var chips: Node3D
var atlas: Texture2D
var card_back: Texture2D
var _chip_models: Dictionary = {}
var _chip_scale := 1.65
var blackjack_result_shown := false
var _card_sound: AudioStreamPlayer
var _chip_sound: AudioStreamPlayer
const CHIP_VALUES := [10000, 5000, 1000, 500, 100, 25]

func setup(table: Dictionary, texture: Texture2D, back: Texture2D = null) -> void:
	atlas = texture
	card_back = back
	global_position = table["table_pos"]
	camera = Camera3D.new()
	camera.fov = 55
	add_child(camera)
	frame_table()
	if table.get("kind") == "bj":
		camera.position = Vector3(0, 2.44, 1.02)
		camera.look_at(to_global(Vector3(0, 0.78, 0.18)))
		camera.fov = 48
		_chip_scale = 2.35
		_card_sound = _make_table_sound(false)
		_chip_sound = _make_table_sound(true)
	camera.make_current()
	var fill := OmniLight3D.new()
	fill.position = Vector3(0.10, 2.75, 0.25)
	fill.light_color = Color(1.0, 0.86, 0.69)
	fill.light_energy = 1.75 if _card_sound != null else 1.35
	fill.omni_range = 4.0
	add_child(fill)
	chips = Node3D.new()
	add_child(chips)
	var templates := ModelLoader.load_model("res://assets/models/neon_pearl_chips.glb")
	if templates != null:
		add_child(templates)
		templates.hide()
		for amount in CHIP_VALUES:
			var chip := templates.find_child("Chip%d" % amount, true, false)
			if chip is MeshInstance3D:
				_chip_models[amount] = chip

func focus_wheel(center: Vector3) -> void:
	camera.global_position = center + Vector3(0.17, 1.09, 0.61)
	camera.look_at(center)
	camera.fov = 49

func frame_table() -> void:
	camera.position = Vector3(0, 2.9, 1.45)
	camera.look_at(to_global(Vector3(0, 0.48, 0.72)))
	camera.fov = 55

func frame_roulette_table() -> void:
	camera.position = Vector3(0, 4.05, 0.47)
	camera.look_at(to_global(Vector3(0, 0.85, 0.45)))
	camera.fov = 46

func felt_pixel(screen: Vector2) -> Vector2:
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var hit: Variant = Plane(Vector3.UP, global_position.y + 0.85).intersects_ray(origin, direction)
	if hit == null:
		return Vector2(-1, -1)
	var point := to_local(hit)
	return Vector2((point.x + 1.5) / 3.0 * 2048, (point.z + 0.8) / 1.6 * 1024)

func clear_cards() -> void:
	for entry in cards.values():
		entry["node"].queue_free()
	cards.clear()

func show_card(key: String, value: int, target: Vector3, delay: float, width: float = 0.137) -> void:
	if atlas == null:
		return
	if cards.has(key):
		var entry: Dictionary = cards[key]
		var node: Sprite3D = entry["node"]
		_size_card(node, width)
		if not (entry["target"] as Vector3).is_equal_approx(target):
			entry["target"] = target
			node.create_tween().tween_property(node, "position", target, 0.18)
		if entry["value"] != value:
			entry["value"] = value
			_flip(node, value, delay)
		return
	var node := Sprite3D.new()
	node.name = "Card_" + key
	node.texture = atlas
	node.region_enabled = true
	node.shaded = false
	node.rotation.x = -PI * 0.5
	# Poker cards are 63 × 88 mm. Keep that aspect at a readable tabletop scale.
	node.set_meta("width", width)
	node.position = Vector3(0.85, 0.96, -0.25)
	node.hide()
	_set_face(node, -1)
	add_child(node)
	cards[key] = {"node": node, "value": value, "target": target}
	var tween := node.create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(node.show)
	tween.tween_property(node, "position", target + Vector3(0, 0.075, 0), 0.17).set_trans(Tween.TRANS_SINE)
	tween.tween_property(node, "position", target, 0.10)
	if _card_sound != null:
		tween.tween_callback(_card_sound.play)
	if value >= 0:
		_flip(node, value, delay + 0.25)

func _flip(node: Sprite3D, value: int, delay: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(delay)
	tween.tween_property(node, "rotation:x", 0.0, 0.11)
	tween.tween_callback(_set_face.bind(node, value))
	tween.tween_property(node, "rotation:x", -PI * 0.5, 0.12)

func _size_card(node: Sprite3D, width: float) -> void:
	node.set_meta("width", width)
	var cell := node.region_rect.size
	node.pixel_size = width / cell.x
	node.scale.y = cell.x * (88.0 / 63.0) / cell.y

func _set_face(node: Sprite3D, value: int) -> void:
	if value < 0 and card_back != null:
		node.texture = card_back
		node.region_rect = Rect2(Vector2.ZERO, card_back.get_size())
		_size_card(node, node.get_meta("width"))
		return
	node.texture = atlas
	var cell := atlas.get_size() / Vector2(13, 5)
	var column := 0 if value < 0 else value % 13
	var row := 4 if value < 0 else floori(float(value) / 13)
	node.region_rect = Rect2(Vector2(column, row) * cell + Vector2.ONE, cell - Vector2.ONE * 2.0)
	_size_card(node, node.get_meta("width"))

func clear_chips() -> void:
	for chip in chips.get_children():
		chips.remove_child(chip)
		chip.queue_free()

func place_stack(at: Vector3, value: int, slide_payout: bool = false) -> void:
	var placed := 0
	for amount in CHIP_VALUES:
		while value >= amount and placed < 7:
			var token: Node3D
			if _chip_models.has(amount):
				token = _chip_models[amount].duplicate()
			else:
				var disk := MeshInstance3D.new()
				var cylinder := CylinderMesh.new()
				cylinder.top_radius = 0.0195
				cylinder.bottom_radius = 0.0195
				cylinder.height = 0.0033
				disk.mesh = cylinder
				token = disk
			token.scale = Vector3.ONE * _chip_scale
			chips.add_child(token)
			token.position = at + Vector3(0, placed * 0.0033 * _chip_scale, 0)
			token.rotation.y = placed * 0.21
			token.set_meta("denomination", amount)
			if slide_payout:
				token.set_meta("blackjack_payout", true)
				var destination := token.position
				token.position = Vector3(0.53, destination.y, -0.29)
				var slide := token.create_tween()
				slide.tween_property(token, "position", destination, 0.38).set_trans(Tween.TRANS_SINE)
				if placed == 0 and _chip_sound != null:
					slide.tween_callback(_chip_sound.play)
			value -= amount
			placed += 1

func settle_blackjack_stack(spot: Vector3, wager: int, returned: int) -> void:
	if returned > wager:
		place_stack(spot + Vector3(0.105, 0, 0), returned - wager, true)
	elif returned == 0:
		var played_sound := false
		for token in chips.get_children():
			if not is_equal_approx(token.position.x, spot.x) or not is_equal_approx(token.position.z, spot.z):
				continue
			var sweep := token.create_tween()
			sweep.tween_property(token, "position:z", -0.30, 0.35).set_trans(Tween.TRANS_SINE)
			if not played_sound and _chip_sound != null:
				sweep.tween_callback(_chip_sound.play)
				played_sound = true
			sweep.tween_callback(token.queue_free)

func _make_table_sound(chip: bool) -> AudioStreamPlayer:
	var sound := AudioStreamPlayer.new()
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(2100)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2099
	var smooth := 0.0
	for i in range(1050):
		var t := float(i) / wave.mix_rate
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.28)
		var strike := smooth * (1.0 if not chip else 0.22)
		if chip:
			strike += 0.45 * sin(t * TAU * 1530.0) + 0.24 * sin(t * TAU * 2470.0)
		data.encode_s16(i * 2, int(strike * 18000.0 * exp(-t * (65.0 if not chip else 115.0))))
	wave.data = data
	sound.stream = wave
	sound.volume_db = -15.0 if chip else -18.0
	sound.max_polyphony = 3
	add_child(sound)
	return sound
