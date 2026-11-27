extends Control
## MainMenu.tscn. The whole screen is built here in code (UiStyle) so main_menu.tscn stays exactly
## as you last saved it; its original nodes are kept but hidden.
##   PLAY            -> starts the match setup's choice right away (defaults: last map, You survive)
##   MATCH SETUP     -> optional: map, play as survivor / monster / AI vs AI, monster look, AI vs AI
##                      speed + camera + reveal, training instances / speed
##   TRAINING        -> parallel AI-vs-AI training on the selected map (watch mode uses it too)
##   SETTINGS        -> video / controls / audio / HUD
## Enter = PLAY, Esc closes an open panel.

const TransportFactory := preload("res://scripts/net/transport_factory.gd")
const MODE_ORDER := [2, 0, 1]  # segment index -> Game.Mode
const MODE_TEXT := ["YOU SURVIVE", "YOU HUNT", "AI vs AI"]
const MODE_LONG := {2: "You survive vs the AI monster", 0: "You hunt as the monster vs the AI survivor", 1: "AI vs AI (watch, trains the memory)"}
const MAP_BLURB := {
	"airport": "The original night airport: terminals, hangars, tarmac. Balanced 50-60% for the monster.",
	"freight_depot": "Container yard, warehouse and docks. Crawl holes, crevices and crawlspaces everywhere - survivor-favoured.",
	"test_range": "Sandbox: hitbox dummies at marked reach / angles, moving and crouched dummies, corridors, steps, ducts, crash wall. Not a real match.",
}

var _bg: TextureRect
var _summary: Label
var _summary_map: Label
var _setup: PanelContainer
var _settings: SettingsPanel
var _side: PanelContainer
var _stats_label: Label
var _winrate: WinRateWidget
var _ai_box: Control
var _map_cards := {}
var _confirm: ConfirmationDialog
var _net_row: HBoxContainer
var _net_status: Label
var _online_btn: Button
var _quick_play_busy := false


func _ready() -> void:
	for n in ["Center"]:
		var old := get_node_or_null(n) as CanvasItem
		if old:
			old.visible = false
	var bgc := get_node_or_null("Background") as ColorRect
	if bgc:
		bgc.color = UiStyle.BG
	_build()
	_refresh()
	Game.map_changed.connect(func(_id: String) -> void: _refresh())


func _build() -> void:
	_bg = TextureRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.modulate = Color(0.32, 0.34, 0.4)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var shade := TextureRect.new()  # left-to-right darkening so the menu column reads
	var grad := GradientTexture2D.new()
	grad.gradient = Gradient.new()
	grad.gradient.set_color(0, Color(UiStyle.BG, 0.97))
	grad.gradient.set_color(1, Color(UiStyle.BG, 0.35))
	grad.fill_from = Vector2(0.0, 0.5)
	grad.fill_to = Vector2(1.0, 0.5)
	shade.texture = grad
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var stripe := ColorRect.new()  # hazard stripe along the left edge
	stripe.color = UiStyle.ACCENT
	stripe.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	stripe.offset_right = 6
	add_child(stripe)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for k in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(k, 80)
	for k in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k, 60)
	add_child(margin)
	var cols := UiStyle.hbox(60)
	margin.add_child(cols)

	# ---------------- left column: title + actions
	var left := UiStyle.vbox(12)
	left.custom_minimum_size = Vector2(500, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.add_child(left)
	left.add_child(UiStyle.label("FacilityBound", 92, UiStyle.TEXT, UiStyle.font_head(true)))
	left.add_child(UiStyle.label("One survivor. One monster. Both learn from every run.", 20, UiStyle.DIM))
	left.add_child(_spacer(18))
	var card := UiStyle.panel(UiStyle.ACCENT, 16)
	var cv := UiStyle.vbox(2)
	card.add_child(cv)
	cv.add_child(UiStyle.section("Next match"))
	_summary_map = UiStyle.label("", 30, UiStyle.TEXT, UiStyle.font_head(true))
	cv.add_child(_summary_map)
	_summary = UiStyle.label("", 17, UiStyle.DIM)
	cv.add_child(_summary)
	left.add_child(card)
	var play := UiStyle.button("PLAY SOLO", true)
	play.custom_minimum_size = Vector2(0, 64)
	play.add_theme_font_size_override("font_size", 34)
	play.tooltip_text = "Opens the room (item 40): pick your side, the map and every rule; the AI fills the other slot."
	play.pressed.connect(Game.open_solo_room)
	left.add_child(play)
	_online_btn = UiStyle.button("PLAY ONLINE", true)
	_online_btn.custom_minimum_size = Vector2(0, 56)
	_online_btn.add_theme_font_size_override("font_size", 28)
	_online_btn.tooltip_text = "One click: look for a game on your network for 2 seconds, or host one if nobody is waiting. Direct peer-to-peer; Steam is not required."
	_online_btn.pressed.connect(_play_online)
	left.add_child(_online_btn)
	_net_status = UiStyle.label("", 16, UiStyle.TEXT)
	left.add_child(_net_status)
	var net_hint := UiStyle.hint("Same Wi-Fi: finds a game automatically. Over the internet, use Advanced with the host's IP or invite code. UPnP tries to open UDP 24680; if it can't, the host forwards that port (or both use Tailscale).", 13)
	net_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(net_hint)
	_net_row = UiStyle.hbox(10)
	left.add_child(_net_row)
	var host_b := UiStyle.button("Advanced: Host by IP")
	host_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_b.tooltip_text = "Open the room yourself (direct IP / LAN or Epic). UDP port 24680; UPnP is tried automatically."
	host_b.pressed.connect(func() -> void: _net_dialog(true))
	var join_b := UiStyle.button("Advanced: Join by IP")
	join_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_b.tooltip_text = "Join a friend's room with their invite code or IP address."
	join_b.pressed.connect(func() -> void: _net_dialog(false))
	_net_row.add_child(host_b)
	_net_row.add_child(join_b)
	var row := UiStyle.hbox(10)
	var train_b := UiStyle.button("TRAINING")
	train_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	train_b.tooltip_text = "Parallel AI-vs-AI training on the selected map (Watch live opens one match with a POV switch)."
	train_b.pressed.connect(func() -> void:
		Game.save_settings()
		Game.start_training())
	row.add_child(train_b)
	left.add_child(row)
	var row2 := UiStyle.hbox(10)
	var set_b := UiStyle.button("SETTINGS")
	set_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_b.pressed.connect(func() -> void: show_settings(true))
	var quit_b := UiStyle.button("QUIT")
	quit_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit_b.pressed.connect(func() -> void: get_tree().quit())
	row2.add_child(set_b)
	row2.add_child(quit_b)
	left.add_child(row2)
	left.add_child(_spacer(8))
	left.add_child(UiStyle.hint("Enter = Play   ·   In a match: Esc = pause   ·   F3 win-rate overlay   ·   F11 fullscreen", 14))

	# ---------------- right side: learning panel / match setup / settings (one at a time)
	var right := Control.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var rc := CenterContainer.new()
	rc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	right.add_child(rc)
	var stack := Control.new()
	rc.add_child(stack)
	_side = _build_learning_panel()
	rc.add_child(_side)
	_setup = _build_setup()
	_setup.visible = false
	rc.add_child(_setup)
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(func() -> void: _side.visible = not _setup.visible)
	rc.add_child(_settings)
	stack.queue_free()

	_confirm = ConfirmationDialog.new()
	_confirm.title = "Reset learning memory"
	_confirm.dialog_text = "Wipe everything both AIs learned on this map (tactics, heat maps, win rate)?\nThis can't be undone."
	_confirm.ok_button_text = "Reset"
	_confirm.confirmed.connect(func() -> void:
		LearningMemory.reset_memory()
		_refresh())
	add_child(_confirm)


func _play_online() -> void:
	if _quick_play_busy:
		return
	_quick_play_busy = true
	if _online_btn:
		_online_btn.disabled = true
	_net_status.text = "Looking for a game..."
	var on_status := func(text: String) -> void:
		if is_instance_valid(_net_status):
			_net_status.text = text
	Game.net.status.connect(on_status)
	var ok: bool = await Game.play_online()
	if Game.net.status.is_connected(on_status):
		Game.net.status.disconnect(on_status)
	_quick_play_busy = false
	if is_instance_valid(_online_btn):
		_online_btn.disabled = false
	if not ok and is_inside_tree():
		_net_status.text = Game.net.last_error if Game.net.last_error != "" else "Could not start online play"
		_net_error(Game.net.last_error)


## Host / join dialog: your name, transport (Epic Online Services or direct IP / LAN), then the
## port when hosting directly or the invite code / address when joining.
func _net_dialog(hosting: bool) -> void:
	var d := ConfirmationDialog.new()
	d.title = "Host a game" if hosting else "Join a game"
	d.ok_button_text = "Host" if hosting else "Join"
	var v := UiStyle.vbox(8)
	v.custom_minimum_size = Vector2(500, 0)
	v.add_child(UiStyle.label("Your name", 16))
	var nm := LineEdit.new()
	nm.text = Game.net.player_name
	v.add_child(nm)
	v.add_child(UiStyle.label("Connection", 16))
	var tsel := OptionButton.new()
	tsel.add_item("Epic Online Services (internet, relay fallback)", 0)
	tsel.add_item("Direct IP / LAN (ENet)", 1)
	var eos_ready: bool = TransportFactory.EosTransport.plugin_loaded() and bool(TransportFactory.EosTransport.new().load_keys().get("ok", false))
	tsel.select(0 if Game.net.transport_kind == "eos" or eos_ready else 1)
	v.add_child(tsel)
	var tlabel := UiStyle.label("", 16)
	v.add_child(tlabel)
	var tgt := LineEdit.new()
	v.add_child(tgt)
	var hint := UiStyle.hint("", 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Fixed width so the wrapped hint gets a real height instead of growing the
	# dialog off-screen (Godot autowrap-in-popup quirk); buttons stay visible.
	hint.custom_minimum_size = Vector2(480, 0)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(hint)
	var refresh := func(idx: int) -> void:
		var eos := idx == 0
		var eos_t = TransportFactory.EosTransport.new()
		var problem := ""
		if eos:
			if not TransportFactory.EosTransport.plugin_loaded():
				problem = TransportFactory.EosTransport.NO_PLUGIN_MSG
			else:
				var lk: Dictionary = eos_t.load_keys()
				problem = "" if bool(lk.get("ok", false)) else str(lk["message"])
		if hosting:
			tlabel.text = "" if eos else "UDP port"
			tgt.visible = not eos
			if tgt.text == "" or not tgt.text.is_valid_int():
				tgt.text = "24680"
			hint.text = problem if problem != "" else ("Epic finds your friend by a 6-letter code and connects you directly, or through Epic's relay if needed. No port forwarding." if eos else "No servers: your PC hosts. Outside your home network the port must be open (UPnP tries it for you) or both of you use Tailscale.")
		else:
			tlabel.text = "Epic invite code" if eos else "Invite code or IP[:port]"
			tgt.placeholder_text = "ABC123" if eos else "ABCDE-FGHJK  or  192.168.1.20:24680"
			hint.text = problem if problem != "" else "Ask the host for the code shown at the top of their room."
		hint.add_theme_color_override("font_color", Color(1, 0.7, 0.3) if problem != "" else Color(0.75, 0.75, 0.8))
		d.reset_size.call_deferred()
	tsel.item_selected.connect(refresh)
	if hosting:
		tgt.text = "24680"
	refresh.call(tsel.selected)
	d.add_child(v)
	d.confirmed.connect(func() -> void:
		Game.net.player_name = nm.text.strip_edges() if nm.text.strip_edges() != "" else "Player"
		Game.net.transport_kind = "eos" if tsel.selected == 0 else "enet"
		var ok: bool
		if hosting:
			ok = await Game.host_online_room(clampi(int(tgt.text), 1024, 65535))
		else:
			ok = await Game.join_online_room(tgt.text)
		if not ok and is_inside_tree():
			_net_error(Game.net.last_error))
	add_child(d)
	d.popup_centered(Vector2i(540, 0))
	d.reset_size.call_deferred()
	(func() -> void:
		var vp := get_viewport().get_visible_rect().size
		d.max_size = Vector2i(int(vp.x) - 40, int(vp.y) - 40)
		d.move_to_center()).call_deferred()


func _net_error(msg: String) -> void:
	var a := AcceptDialog.new()
	a.title = "Could not connect"
	a.dialog_text = msg if msg != "" else "Unknown error"
	a.dialog_autowrap = true
	a.min_size = Vector2i(520, 0)
	add_child(a)
	a.popup_centered()


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _build_learning_panel() -> PanelContainer:
	var p := UiStyle.panel(Color(0, 0, 0, 0), 22)
	p.custom_minimum_size = Vector2(640, 0)
	var v := UiStyle.vbox(10)
	p.add_child(v)
	v.add_child(UiStyle.section("Learning on this map"))
	_winrate = (load("res://scenes/ui/win_rate_widget.tscn") as PackedScene).instantiate()
	v.add_child(_winrate)
	_stats_label = UiStyle.hint("", 15)
	v.add_child(_stats_label)
	var r := UiStyle.hbox(10)
	r.alignment = BoxContainer.ALIGNMENT_END
	var reset := UiStyle.button("Reset learning memory…")
	reset.add_theme_color_override("font_color", UiStyle.MONSTER.lightened(0.2))
	reset.pressed.connect(func() -> void: _confirm.popup_centered())
	r.add_child(reset)
	v.add_child(r)
	return p


func _build_setup() -> PanelContainer:
	var p := UiStyle.panel(UiStyle.ACCENT, 24)
	p.custom_minimum_size = Vector2(760, 0)
	var v := UiStyle.vbox(10)
	p.add_child(v)
	var head := UiStyle.hbox(10)
	var h := UiStyle.heading("Match setup", 34)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(h)
	var dflt := UiStyle.button("Defaults")
	dflt.pressed.connect(_defaults)
	head.add_child(dflt)
	v.add_child(head)
	v.add_child(UiStyle.hint("Optional - PLAY uses whatever is set here (remembered between launches). Training and Watch live use the same map."))
	# map cards
	v.add_child(UiStyle.section("Map"))
	var maps := UiStyle.hbox(12)
	for id in Game.MAPS:
		maps.add_child(_map_card(id))
	v.add_child(maps)
	# mode
	v.add_child(UiStyle.section("Play as"))
	v.add_child(UiStyle.segmented(MODE_TEXT, MODE_ORDER.find(int(Game.setup["mode"])), func(i: int) -> void:
		Game.setup["mode"] = MODE_ORDER[i]
		_refresh(), [UiStyle.SURVIVOR, UiStyle.MONSTER, UiStyle.ACCENT]))
	var two := UiStyle.hbox(24)
	var a := UiStyle.vbox(6)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.add_child(UiStyle.section("Monster look"))
	a.add_child(UiStyle.segmented(["Default", "Original", "Dark"], int(Game.setup["monster_look"]) + 1, func(i: int) -> void:
		Game.setup["monster_look"] = i - 1
		_refresh()))
	two.add_child(a)
	var b := UiStyle.vbox(6)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rules := load("res://balance/game_rules.tres") as GameRules
	b.add_child(UiStyle.section("Training instances"))
	var inst := [0, 2, 4, 6, 8]
	b.add_child(UiStyle.segmented(["Default (%d)" % rules.training_instances, "2", "4", "6", "8"], maxi(0, inst.find(int(Game.setup["train_instances"]))), func(i: int) -> void:
		Game.setup["train_instances"] = inst[i]))
	two.add_child(b)
	v.add_child(two)
	# AI vs AI options
	var ai := UiStyle.vbox(6)
	_ai_box = ai
	ai.add_child(UiStyle.section("AI vs AI"))
	var ai_row := UiStyle.hbox(24)
	var s1 := UiStyle.vbox(4)
	s1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s1.add_child(UiStyle.hint("Speed (1-4 keys in game)", 14))
	var speeds := [1.0, 2.0, 4.0, 8.0]
	s1.add_child(UiStyle.segmented(["1x", "2x", "4x", "8x"], maxi(0, speeds.find(float(Game.setup["ai_speed"]))), func(i: int) -> void:
		Game.setup["ai_speed"] = speeds[i]))
	ai_row.add_child(s1)
	var s2 := UiStyle.vbox(4)
	s2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s2.add_child(UiStyle.hint("Start camera (Tab cycles)", 14))
	s2.add_child(UiStyle.segmented(["Survivor", "Monster", "Overview"], int(Game.setup["ai_camera"]), func(i: int) -> void:
		Game.setup["ai_camera"] = i))
	ai_row.add_child(s2)
	ai.add_child(ai_row)
	var rev := CheckButton.new()
	rev.text = "Reveal everything (both AIs, hidden panels)  -  R in game"
	rev.button_pressed = bool(Game.setup["reveal"])
	rev.focus_mode = Control.FOCUS_NONE
	rev.toggled.connect(func(on: bool) -> void: Game.setup["reveal"] = on)
	ai.add_child(rev)
	v.add_child(ai)
	v.add_child(UiStyle.rule())
	var foot := UiStyle.hbox(10)
	foot.alignment = BoxContainer.ALIGNMENT_END
	var back := UiStyle.button("Back")
	back.pressed.connect(func() -> void: show_setup(false))
	var go := UiStyle.button("PLAY", true)
	go.custom_minimum_size = Vector2(200, 0)
	go.pressed.connect(Game.play_setup)
	foot.add_child(back)
	foot.add_child(go)
	v.add_child(foot)
	return p


func _map_card(id: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(350, 0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UiStyle.vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 8
	v.offset_top = 8
	v.offset_right = -8
	v.offset_bottom = -8
	var img := TextureRect.new()
	img.texture = load("res://art/ui/map_%s.jpg" % id) as Texture2D
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.custom_minimum_size = Vector2(0, 150)
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(img)
	var t := UiStyle.label(Game.MAPS[id]["name"].get_slice(" (", 0).to_upper(), 24, UiStyle.TEXT, UiStyle.font_head(true))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(t)
	var d := UiStyle.hint(MAP_BLURB.get(id, ""), 14)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(d)
	b.add_child(v)
	b.custom_minimum_size.y = 270
	b.add_theme_stylebox_override("normal", UiStyle.box(Color(0.07, 0.085, 0.1), UiStyle.BORDER, 1, 4))
	b.add_theme_stylebox_override("hover", UiStyle.box(Color(0.1, 0.115, 0.135), UiStyle.ACCENT.darkened(0.3), 1, 4))
	b.add_theme_stylebox_override("pressed", UiStyle.box(Color(0.12, 0.1, 0.06), UiStyle.ACCENT, 3, 4))
	b.add_theme_stylebox_override("hover_pressed", UiStyle.box(Color(0.12, 0.1, 0.06), UiStyle.ACCENT, 3, 4))
	b.pressed.connect(func() -> void:
		Game.set_map(id)
		_refresh())
	_map_cards[id] = b
	return b


func _defaults() -> void:
	Game.setup = {"mode": 2, "monster_look": -1, "ai_speed": 1.0, "ai_camera": 2, "reveal": false, "train_instances": 0, "train_speed": 0.0}
	Game.set_map("airport")
	Game.save_settings()
	var was := _setup.visible
	_setup.queue_free()
	_setup = _build_setup()
	_setup.visible = was
	_side.get_parent().add_child(_setup)
	_refresh()


## Open / close the match setup panel (also used by tools/ui_shots.gd).
func show_setup(on: bool) -> void:
	_settings.visible = false
	_setup.visible = on
	_side.visible = not on
	if not on:
		Game.save_settings()
	_refresh()


func show_settings(on: bool) -> void:
	_setup.visible = false
	_side.visible = not on
	if on:
		_settings.open()
	else:
		_settings.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER:
			if not _settings.visible:
				Game.open_solo_room()
		elif event.physical_keycode == KEY_ESCAPE and _setup.visible:
			show_setup(false)


func _refresh() -> void:
	var m := int(Game.setup["mode"])
	_summary_map.text = Game.map_name().get_slice(" (", 0).to_upper()
	_summary.text = "PLAY SOLO opens the room: your side, the map and every rule (the AI fills the other slot)"
	_summary.add_theme_color_override("font_color", UiStyle.DIM)
	_bg.texture = load("res://art/ui/map_%s.jpg" % Game.map_id) as Texture2D
	for id in _map_cards:
		(_map_cards[id] as Button).set_pressed_no_signal(id == Game.map_id)
	if _ai_box:
		_ai_box.modulate.a = 1.0 if m == 1 else 0.45
	var d: Dictionary = LearningMemory.data
	_stats_label.text = "%s  ·  %d runs on the scoreboard (%d monster wins, %d escapes, %d time-ups)  ·  %d runs learned from in total" % [
		Game.map_name().get_slice(" (", 0), int(d.get("runs", 0)), int(d.get("hunter_wins", 0)), int(d.get("survivor_wins", 0)), int(d.get("timeouts", 0)), int(d.get("lifetime_runs", 0))]
	if _winrate:
		_winrate.refresh()
