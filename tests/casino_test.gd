extends SceneTree
## Casino integration (headless): enter, cage buy/sell, a full BJ
## hand through the real UI flow, a roulette spin, poker buy-in and
## leave, the VIP gate for non-GOLD and GOLD players.
const SafeArea := preload("res://ui_safe_area.gd")
const ROL := preload("res://casino/roulette_logic.gd")

var frames: int = 0
var main: Node
var player: Node3D
var cui: Node
var stage: int = 0
var stage_t: int = 0
var fails: int = 0
var casino_i: int = -1
var site: Dictionary = {}
var cz: Dictionary = {}
var chips_before: int = 0
var last_ball_angle := INF

func _ok(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		fails += 1
		print("FAIL ", label)

func _shot(name: String) -> void:
	if "--table-shots" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute("/workspace/neon-casino-table-preview")
		root.get_texture().get_image().save_png("/workspace/neon-casino-table-preview/" + name + ".png")

func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)

func _find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n as Button
	for c in n.get_children():
		var r: Button = _find_button(c, text)
		if r != null:
			return r
	return null

func _table(kind: String, vip: bool = false) -> Dictionary:
	for t in cz["tables"]:
		if String(t["kind"]) == kind and bool(t["vip"]) == vip:
			return t
	return {}

func _process(_delta: float) -> bool:
	frames += 1
	stage_t += 1
	if frames == 20 and stage == 0:
		main.call("start_game")
		var game_hud: CanvasLayer = main.get("hud")
		var full := root.get_visible_rect()
		for left in [0, 92]:
			var safe := Rect2(Vector2(left, 0), full.size - Vector2(92, 26))
			game_hud.set("_safe_rect", safe)
			game_hud.call("_apply_safe_layout", full)
			var buttons: Dictionary = game_hud.get("touch_buttons")
			var inside := true
			for control in buttons.values() + [game_hud.get("minimap"), game_hud.get("joystick"), game_hud.get("_settings_button")]:
				inside = inside and safe.encloses(control.get_global_rect())
			_ok(inside, "gameplay touch controls, minimap and settings stay inside either landscape safe area")
		game_hud.call("_layout")
		player = main.get("player")
		cui = main.get("casino_ui")
		var sites: Array = main.get("city").get("shop_sites")
		for i in range(sites.size()):
			if String(sites[i]["kind"]) == "casino":
				casino_i = i
				site = sites[i]
				cz = site["casino"]
		_ok(casino_i >= 0, "casino site found")
		var circle_faces_room := false
		for child in main.get("city").get_children():
			if child is Label3D and child.text == "NEON CIRCLE":
				circle_faces_room = child.global_basis.z.dot(Vector3.RIGHT) > 0.99
		_ok(circle_faces_room, "NEON CIRCLE front faces room (+X)")
		main.set("money", 5000)
		player.global_position = site["door_pos"]
		stage = 1
		stage_t = 0
	elif stage == 1 and stage_t > 10:
		main.call("interact")
		_ok(int(main.get("in_shop")) == casino_i, "entered casino")
		player.global_position = (cz["cage_pos"] as Array)[1]
		stage = 2
		stage_t = 0
	elif stage == 2 and stage_t > 10:
		main.call("interact")
		_ok(_find_button(cui.get("_root"), "チップを買う") != null, "cage panel opened")
		cui.set("_cage_amount", 1000)
		_find_button(cui.get("_root"), "チップを買う").emit_signal("pressed")
		_ok(int(main.get("chips")) == 1000 and int(main.get("money")) == 4000, "bought 1000 chips")
		cui.set("_cage_amount", 400)
		_find_button(cui.get("_root"), "換金する").emit_signal("pressed")
		_ok(int(main.get("chips")) == 600 and int(main.get("money")) == 4400, "sold 400 chips back")
		cui.call("_close_panel")
		main.set("chips", 100000)
		# --- blackjack: seat and play one hand to settlement ---
		player.global_position = _table("bj")["seat_pos"]
		stage = 3
		stage_t = 0
	elif stage == 3 and stage_t > 10:
		_ok("CHIP 100000" in String(main.get("hud").get("money_label").text), "HUD receives live chip balance")
		main.call("interact")
		_ok(not (cui.get("_seated") as Dictionary).is_empty(), "seated at BJ")
		_ok(not bool(player.get("input_enabled")), "player input locked while seated")
		cui.set("_bj_bet", 100)
		cui.call("_render_bj")
		var pending_stack: Node3D = cui.get("_table_view").chips.get_child(0)
		var pending_position := pending_stack.position
		var cards: Array = [9, 5, 8, 18, 2, 9]
		cards.resize(80)
		for i in range(6, cards.size()):
			cards[i] = 6
		cui.set("_bj_shoe", preload("res://casino/blackjack_logic.gd").Shoe.stacked(cards))
		chips_before = int(main.get("chips"))
		cui.call("_bj_deal")
		_ok(cui.get("_bj") != null, "BJ hand dealt")
		var table_view: Node3D = cui.get("_table_view")
		_ok(table_view != null and root.get_camera_3d() == table_view.camera,
			"seated camera shows the occupied blackjack table")
		_ok(table_view.cards.size() >= 4 and table_view.chips.get_child_count() > 0,
			"3D cards and chips are on the blackjack table")
		var token := table_view.chips.get_child(0) as MeshInstance3D
		_ok(token.get_meta("denomination", 0) == 100 and token.mesh is ArrayMesh,
			"100-chip bet uses the UV-mapped Blender chip")
		_ok(token.position.is_equal_approx(pending_position) and is_zero_approx(token.position.x),
			"the bet stays in the center betting spot through the deal")
		var hole: Sprite3D = table_view.cards["D1"]["node"]
		_ok(hole.texture == table_view.card_back, "dealer hole card uses the Pearl lattice back")
		var dealer_target: Vector3 = table_view.cards["D0"]["target"]
		_ok(dealer_target.z - 0.1 > -0.285, "dealer row stays forward of the tray")
		var player_target: Vector3 = table_view.cards["P0_0"]["target"]
		var card_half_depth := 0.202 * (88.0 / 63.0) * 0.5
		_ok(dealer_target.z + card_half_depth < player_target.z - card_half_depth
			and player_target.z + card_half_depth < token.position.z - 0.0195 * token.scale.x,
			"dealer cards, player cards and chips have separate areas on the felt")
		var player_edge: Vector2 = table_view.camera.unproject_position(
			table_view.to_global(player_target + Vector3(0.0, 0.0, 0.1)))
		_ok(player_edge.y < root.get_visible_rect().size.y * 0.80,
			"blackjack player cards fit above the betting panel")
		var card: Sprite3D = table_view.cards["P0_0"]["node"]
		_ok(is_equal_approx((card.region_rect.size.y * card.scale.y) / card.region_rect.size.x, 88.0 / 63.0),
			"blackjack card uses the poker aspect ratio")
		var score := (cui.get("_root") as Control).find_child("PlayerScore0", true, false)
		_ok(score != null and score.get_child(0).text == "—", "score stays hidden during the deal")
		stage = 4
		stage_t = 0
	elif stage == 4:
		if stage_t < 70:
			return false
		if stage_t == 70:
			_shot("blackjack")
			var logical := Rect2(0, 0, 1400, 648)
			var pixel_to_logical := Transform2D.IDENTITY.scaled(Vector2(0.5, 0.5))
			var left_safe: Rect2 = SafeArea.ios_rect(logical, pixel_to_logical, Rect2(224, 0, 2576, 1248))
			var right_safe: Rect2 = SafeArea.ios_rect(logical, pixel_to_logical, Rect2(0, 0, 2576, 1248))
			_ok(left_safe == Rect2(112, 0, 1288, 624) and right_safe == Rect2(0, 0, 1288, 624),
				"blackjack converts either landscape cutout and home bar to viewport coordinates")
			var fallback: Rect2 = SafeArea.ios_rect(logical, pixel_to_logical, Rect2(0, 0, 2800, 1296))
			_ok(fallback.position.x > 0 and fallback.end.x < logical.end.x and fallback.end.y < logical.end.y,
				"blackjack reserves both sides and the home bar when iOS reports the full display")
			var footer := (cui.get("_root") as Control).find_child("BlackjackFooter", true, false) as Control
			var hit := _find_button(footer, "ヒット")
			var stand := _find_button(footer, "スタンド")
			var split := _find_button(footer, "スプリット")
			_ok(root.get_visible_rect().encloses(footer.get_global_rect())
				and hit.global_position.y == stand.global_position.y and hit.size.x > split.size.x and split.disabled,
				"blackjack uses a single in-bounds toolbar with wide primary and disabled split controls")
		var bj: RefCounted = cui.get("_bj")
		if bj != null:
			var guard: int = 0
			while String(bj.get("phase")) == "insurance" and guard < 4:
				bj.call("decline_insurance")
				cui.call("_bj_after_action")
				guard += 1
			guard = 0
			while String(bj.get("phase")) == "player" and guard < 40:
				bj.call("stand")
				cui.call("_bj_after_action", false)
				guard += 1
		var table_view: Node3D = cui.get("_table_view")
		if stage_t == 70:
			_ok(main.get("chips") == chips_before + 100 and main.get("_save_snapshot")["chips"] == chips_before + 100,
				"winning payout is saved before the dealer reveal")
			_ok(table_view.cards["D1"]["node"].texture == table_view.card_back and not table_view.cards.has("D2"),
				"dealer hole stays face-down before the reveal and extra cards are withheld")
			_ok(not table_view.blackjack_result_shown and table_view.chips.get_child_count() == 1,
				"only the stake is on the table before the reveal ends")
			_ok(cui.call("_bj_total_text", [9, 0], false) == "21", "split 21 displays as 21")
		if stage_t == 150:
			_ok(table_view.cards["D1"]["node"].texture == table_view.atlas
				and table_view.cards.has("D2") and not table_view.cards.has("D3"),
				"dealer turns the hole card and deals extra cards one at a time")
		if stage_t in [70, 101, 150, 180]:
			var player_score := (cui.get("_root") as Control).find_child("PlayerScore0", true, false)
			_ok(player_score != null and player_score.get_child(0).text == "19"
				and player_score.get_child(0).modulate.a == 1.0,
				"confirmed player score stays fully visible on dealer frame %d" % stage_t)
		var finished: bool = bool(cui.get("_bj_settled")) and cui.get("_bj_deal_lock") <= 0.0 and cui.get("_bj_reveal_t") <= 0.0
		if finished or stage_t > 600:
			var score := (cui.get("_root") as Control).find_child("DealerScore", true, false)
			_ok(score != null and score.get_child(0).text != "—", "dealer score appears after the last reveal")
			_shot("blackjack_result")
			_ok(bool(cui.get("_bj_settled")), "BJ hand settled after reveal")
			var tokens: Array = table_view.chips.get_children()
			var payout_tokens := tokens.filter(func(token: Node) -> bool: return token.has_meta("blackjack_payout"))
			_ok(tokens.size() == 2 and payout_tokens.size() == 1 and payout_tokens[0].get_meta("denomination") == 100,
				"winning hand shows the original wager and a separate stack of profit")
			cui.call("_render_bj")
			_ok(tokens == table_view.chips.get_children(), "refreshing the result leaves the payout animation intact")
			var expect: int = chips_before - 100
			for r in bj.call("results"):
				expect += int(r["returned"])
			_ok(int(main.get("chips")) == expect, "BJ chips match session results (%d == %d)" % [int(main.get("chips")), expect])
			cui.call("force_leave")
			_ok(bool(player.get("input_enabled")), "input restored after forced leave")
			_ok(main.get("chips") == expect, "forced leave does not duplicate the saved payout")
			_ok(root.get_camera_3d() == player.get("_camera") and main.get("hud").visible,
				"walking camera and HUD restored")
			stage = 5
			stage_t = 0
	elif stage == 5 and stage_t > 10:
		# --- roulette: seat, place a straight bet, spin ---
		player.global_position = _table("roulette")["seat_pos"]
		main.call("interact")
		_ok(not (cui.get("_seated") as Dictionary).is_empty(), "seated at roulette")
		stage = 51
		stage_t = 0
	elif stage == 51 and stage_t > 8:
		var spin_button := _find_button(cui.get("_root"), "SPIN")
		var leave_button := _find_button(cui.get("_root"), "離席")
		_ok(root.get_visible_rect().encloses(spin_button.get_global_rect())
			and root.get_visible_rect().encloses(leave_button.get_global_rect()),
			"roulette action buttons fully visible")
		_shot("roulette_betting")
		var view: Node3D = cui.get("_table_view")
		cui.set("_roul_denom", 100)
		_ok(bool(cui.call("_bet_on_felt", Vector2(1700, 875))), "printed 19-36 accepts a bet near its left edge")
		var outside_bets: Array = cui.get("_roul_bets")
		_ok(outside_bets.size() == 1 and outside_bets[0]["label"] == "high 19-36",
			"tapping 19-36 selects that outside bet")
		if view.chips.get_child_count() == 1:
			var outside_chip: Node3D = view.chips.get_child(0)
			var chip_pixel := Vector2((outside_chip.position.x + 1.5) / 3 * 2048,
				(outside_chip.position.z + 0.8) / 1.6 * 1024)
			_ok(chip_pixel.is_equal_approx(Vector2(1780.25, 872.5)),
				"the chip lands in the center of printed 19-36")
		_ok(not bool(cui.call("_bet_on_felt", Vector2(1960, 875))), "blank felt beside 19-36 rejects the bet")
		outside_bets.clear()
		cui.call("_render_roulette")
		var felt := Vector3((650.0 + 2.5 * 1240.0 / 12.0) / 2048.0 * 3.0 - 1.5,
			0.85, (80.0 + 0.5 * 545.0 / 3.0) / 1024.0 * 1.6 - 0.8)
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = true
		button.position = view.camera.unproject_position(view.to_global(felt))
		cui.set("_roul_denom", 100)
		root.push_input(button, true)
		var bets: Array = cui.get("_roul_bets")
		_ok(bets.size() == 1 and bets[0]["numbers"] == [7],
			"tapping printed 7 through the seated camera places its bet")
		_ok((cui.get("_root") as Control).find_child("BetScroll", true, false) == null,
			"occupied roulette has no scrolling bet grid")
		chips_before = int(main.get("chips"))
		cui.call("_roul_spin")
		var table_view: Node3D = cui.get("_table_view")
		var wheel_center: Vector3 = _table("roulette")["wheel"]["center"]
		_ok(root.get_camera_3d() == table_view.camera and table_view.camera.global_position.distance_to(wheel_center) < 1.4,
			"roulette camera moves close to the occupied wheel")
		_ok(not (cui.get("_spin") as Dictionary).is_empty(), "roulette spin started")
		(cui.get("_spin") as Dictionary)["dur"] = 1.0
		stage = 6
		stage_t = 0
	elif stage == 6 and stage_t < 63:
		if stage_t == 44:
			_shot("roulette")
		elif stage_t == 62:
			_shot("roulette_landed")
		if stage_t >= 20:
			var wheel: Node3D = _table("roulette")["wheel"]["pivot"]
			var ball: Node3D = cui.get("_ball")
			var local := wheel.to_local(ball.global_position)
			var angle := atan2(local.z, local.x)
			if last_ball_angle != INF and wrapf(angle - last_ball_angle, -PI, PI) > 0.0001:
				_ok(false, "ball reversed near the pockets")
			last_ball_angle = angle
	elif stage == 6:
		_ok((cui.get("_spin") as Dictionary).is_empty(), "roulette spin finished")
		var after: int = int(main.get("chips"))
		_ok(after == chips_before - 100 or after == chips_before - 100 + 3600,
			"roulette chips consistent (after=%d)" % after)
		var ball: Node3D = cui.get("_ball")
		var wheel: Node3D = _table("roulette")["wheel"]["pivot"]
		var calibration := preload("res://casino/roulette_wheel.gd")
		var local := wheel.to_local(ball.global_position)
		_ok(ball.visible and is_equal_approx(Vector2(local.x, local.z).length(), calibration.POCKET_RADIUS)
			and is_equal_approx(local.y, calibration.POCKET_HEIGHT + calibration.BALL_RADIUS),
			"ball rests on the pocket floor inside the rotor")
		var result: int = calibration.result_at(wheel, ball.global_position)
		_ok(result == int(cui.get("_roulette_landed_pocket")) and
			after == chips_before - 100 + (3600 if result == 7 else 0),
			"landed pocket determines the actual payment")
		var all_labels_match := true
		for label in wheel.get_node("PocketNumbers").get_children():
			if label is Label3D and int(label.text) != calibration.result_at(wheel, label.global_position):
				all_labels_match = false
		_ok(all_labels_match and wheel.get_node("PocketNumbers").get_child_count() == 38,
			"all 37 rotor numbers match their sectors")
		cui.call("_unseat")
		stage = 7
		stage_t = 0
	elif stage == 7 and stage_t > 10:
		# --- poker: buy-in, a few CPU steps, leave with the stack ---
		var hud: Node = main.get("hud")
		var shortcut := InputEventKey.new()
		shortcut.keycode = KEY_ESCAPE
		shortcut.pressed = true
		root.push_input(shortcut)
		_ok(paused and hud.get("_settings").visible, "Escape opens settings and pauses the world")
		main.set("chips", 0)
		var entry: LineEdit = hud.get("_settings_code")
		entry.text_submitted.emit("INVALID")
		_ok(main.get("chips") == 0, "an invalid code does not add chips")
		entry.text_submitted.emit("  poker2500  ")
		var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://neon_save.json"))
		_ok(main.get("chips") == 2500 and int(saved["chips"]) == 2500,
			"the settings code saves a full poker buy-in")
		root.push_input(shortcut)
		_ok(not paused and not hud.get("_settings").visible, "Escape closes settings and resumes play")
		player.global_position = _table("poker")["seat_pos"]
		chips_before = int(main.get("chips"))
		main.call("interact")
		_ok(cui.get("_pk") != null, "poker game created")
		_ok(int(main.get("chips")) == chips_before - 2500, "poker buy-in deducted")
		stage = 8
		stage_t = 0
	elif stage == 8 and stage_t > 120:
		var leave: Button = _find_button(cui.get("_root"), "離席")
		_ok(leave != null, "poker leave button present")
		if leave != null:
			leave.emit_signal("pressed")
		_ok((cui.get("_seated") as Dictionary).is_empty(), "left poker table")
		_ok(int(main.get("chips")) > chips_before - 2500 - 100, "stack returned on leave")
		stage = 9
		stage_t = 0
	elif stage == 9 and stage_t > 10:
		# --- VIP gate: non-GOLD is pushed out, GOLD may stay ---
		main.set("casino_stats", {"total_bet": 0, "total_returned": 0})
		var c: Vector3 = cz["center"]
		player.global_position = c + Vector3(30, 0.2, -20)
		stage = 10
		stage_t = 0
	elif stage == 10 and stage_t > 15:
		var out: Vector3 = cz["vip_door_out"]
		_ok(player.global_position.distance_to(out) < 1.5, "non-GOLD pushed out of VIP")
		main.set("casino_stats", {"total_bet": 100000000, "total_returned": 0})
		var c2: Vector3 = cz["center"]
		player.global_position = c2 + Vector3(30, 0.2, -20)
		stage = 11
		stage_t = 0
	elif stage == 11 and stage_t > 15:
		_ok(player.global_position.x > cz["center"].x + 25.0, "GOLD may stay in VIP")
		player.global_position = site["exit_pos"]
		stage = 12
		stage_t = 0
	elif stage == 12 and stage_t > 10:
		main.call("interact")
		_ok(int(main.get("in_shop")) == -1, "exited casino")
		print("CASINO_TEST_DONE fails=", fails)
		quit(1 if fails > 0 else 0)
	return false

