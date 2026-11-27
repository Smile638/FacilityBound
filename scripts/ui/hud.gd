extends CanvasLayer
const DotsScript = preload("res://scripts/ui/monster_heartbeat_dots.gd")
## HUD.tscn + the UI overhaul (UiStyle, built in code on top of the scene): objective chips,
## speed / dash meter, interaction prompt card, hearing cue (edge glow), control hints, pause
## menu (Esc: resume / restart / settings / main menu) and the end screen.

@export var announce_time := 2.5

@onready var mode_label: Label = %ModeLabel
@onready var objectives_label: Label = %ObjectivesLabel
@onready var status_label: Label = %StatusLabel
@onready var timer_label: Label = %TimerLabel
@onready var announce_label: Label = %AnnounceLabel
## Edge glows indexed by quadrant: 0 front (top), 1 right, 2 back (bottom), 3 left.
@onready var cue_rects: Array = [%CueFront, %CueRight, %CueBack, %CueLeft]
@onready var prompt_label: Label = %PromptLabel
@onready var progress: ProgressBar = %InteractProgress
@onready var help_label: Label = %HelpLabel
@onready var debug_label: Label = %DebugLabel

var world: World
const WIN_RATE_SCENE := preload("res://scenes/ui/win_rate_widget.tscn")
## Big win-rate panel on the end screen and the compact in-game overlay (F3 / console `winrate`).
var end_winrate: WinRateWidget
var overlay_winrate: WinRateWidget
var _announce_until := 0.0
## Live watch (training panel): "Watching: Monster / Survivor" + switch button.
var watch_label: Label
var watch_button: Button
var _started_at := 0.0

# overhaul widgets
var end_panel: Control  # full-screen end screen (the scene's old EndPanel stays hidden)
var result_label: Label
var stats_label: RichTextLabel
var _result_sub: Label
var _top: PanelContainer
var _mode_chip: PanelContainer
var _map_label: Label
var _chip_power: PanelContainer
var _chip_key: PanelContainer
var _chip_hacks: PanelContainer
var _chip_time: PanelContainer
var _meter_panel: PanelContainer
var _meter_name: Label
var _meter_bar: ProgressBar
var _meter_val: Label
var _stam_row: HBoxContainer   # monster sprint stamina (item 33)
var _stam_name: Label
var _stam_bar: ProgressBar
var _hp_row: HBoxContainer
var _hp_name: Label
var _hp_bar: ProgressBar
var _atk_label: Label
var _hurt_flash: ColorRect
var _prompt_card: PanelContainer
var _pause_root: Control
var _pause_panel: PanelContainer
var _pause_sub: Label
var _settings: SettingsPanel

const HELP := [
	"WASD move  ·  Mouse look  ·  Shift sprint  ·  LMB swing  ·  Q / MMB stomp (sprint + Q: heavy cleave)  ·  Space / RMB dash  ·  E duct / re-board  ·  Esc pause",
	"Tab camera (survivor / monster / overview)  ·  R reveal  ·  1-4 speed  ·  Esc pause",
	"WASD move  ·  Shift run (loud)  ·  Ctrl/C crouch (quiet, fits under covers)  ·  F flashlight  ·  hold E interact  ·  Esc pause",
]
const MODE_TAG := ["YOU HUNT", "AI vs AI", "YOU SURVIVE"]


func setup(p_world: World) -> void:
	world = p_world
	var dots = DotsScript.new()
	dots.world = p_world
	add_child(dots)
	_hurt_flash = ColorRect.new()
	_hurt_flash.color = Color(0.7, 0.05, 0.05, 0.0)
	_hurt_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt_flash.z_index = 30
	add_child(_hurt_flash)
	_build_hit_marker()
	if not Game.events.event.is_connected(_on_feedback_event):
		Game.events.event.connect(_on_feedback_event)
	process_mode = Node.PROCESS_MODE_ALWAYS  # the pause menu lives here
	help_label.text = HELP[Game.mode]
	%Crosshair.visible = not Game.is_spectate()
	mode_label.text = Game.MODE_NAMES[Game.mode]
	_started_at = Time.get_ticks_msec() / 1000.0
	for r in cue_rects:
		(r as CanvasItem).material = (r as CanvasItem).material.duplicate()
	_restyle()
	overlay_winrate = WIN_RATE_SCENE.instantiate()
	overlay_winrate.compact = true
	add_child(overlay_winrate)
	overlay_winrate.size = Vector2(300, 92)
	overlay_winrate.position = Vector2(get_viewport().get_visible_rect().size.x - 316, 16)
	overlay_winrate.visible = Game.show_winrate_overlay
	if Game.watch_live:
		_build_watch_bar()


# ------------------------------------------------------------------ build
func _restyle() -> void:
	var old_end := get_node_or_null("EndPanel") as Control
	if old_end:
		old_end.visible = false
	for n in [mode_label, objectives_label, timer_label]:
		n.visible = false
	var info := get_node_or_null("Info") as Control
	if info:
		info.position = Vector2(18, 150)  # only the F-key AI debug text is left in there
	# top-left objective card
	_top = UiStyle.panel(_mode_color(), 12)
	_top.position = Vector2(16, 14)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tv := UiStyle.vbox(6)
	_top.add_child(tv)
	var tr := UiStyle.hbox(10)
	_mode_chip = UiStyle.chip(MODE_TAG[Game.mode], _mode_color())
	tr.add_child(_mode_chip)
	_map_label = UiStyle.label(Game.map_name().get_slice(" (", 0).to_upper(), 18, UiStyle.DIM, UiStyle.font_head(false))
	tr.add_child(_map_label)
	tv.add_child(tr)
	var chips := UiStyle.hbox(6)
	_chip_power = UiStyle.chip("POWER OFF")
	_chip_key = UiStyle.chip("KEYCARD -")
	_chip_hacks = UiStyle.chip("HACKS 0/2")
	_chip_time = UiStyle.chip("0:00")
	for c in [_chip_power, _chip_key, _chip_hacks, _chip_time]:
		chips.add_child(c)
	tv.add_child(chips)
	add_child(_top)
	# bottom-left status / meter card
	_meter_panel = UiStyle.panel(Color(0, 0, 0, 0), 12)
	_meter_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_panel.custom_minimum_size = Vector2(360, 0)
	var mv := UiStyle.vbox(4)
	_meter_panel.add_child(mv)
	var mr := UiStyle.hbox(8)
	_meter_name = UiStyle.label("SPEED", 16, UiStyle.ACCENT, UiStyle.font_head(false))
	_meter_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_meter_val = UiStyle.label("", 16, UiStyle.TEXT, UiStyle.font_bold())
	mr.add_child(_meter_name)
	mr.add_child(_meter_val)
	mv.add_child(mr)
	_meter_bar = ProgressBar.new()
	_meter_bar.show_percentage = false
	_meter_bar.custom_minimum_size = Vector2(0, 8)
	mv.add_child(_meter_bar)
	_stam_row = UiStyle.hbox(8)
	_stam_name = UiStyle.label("STAMINA", 13, UiStyle.DIM, UiStyle.font_head(false))
	_stam_name.custom_minimum_size = Vector2(96, 0)
	_stam_row.add_child(_stam_name)
	_stam_bar = ProgressBar.new()
	_stam_bar.show_percentage = false
	_stam_bar.custom_minimum_size = Vector2(0, 6)
	_stam_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stam_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stam_row.add_child(_stam_bar)
	_stam_row.visible = false
	mv.add_child(_stam_row)
	_hp_row = UiStyle.hbox(8)
	_hp_name = UiStyle.label("HEALTH", 13, UiStyle.DIM, UiStyle.font_head(false))
	_hp_name.custom_minimum_size = Vector2(96, 0)
	_hp_row.add_child(_hp_name)
	_hp_bar = ProgressBar.new()
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(0, 8)
	_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hp_bar.max_value = 100.0
	_hp_row.add_child(_hp_bar)
	_hp_row.visible = false
	mv.add_child(_hp_row)
	_atk_label = UiStyle.label("", 13, UiStyle.DIM, UiStyle.font_head(false))
	_atk_label.visible = false
	mv.add_child(_atk_label)
	status_label.get_parent().remove_child(status_label)
	status_label.modulate = Color.WHITE
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.add_theme_color_override("font_color", UiStyle.TEXT)
	mv.add_child(status_label)
	add_child(_meter_panel)
	_meter_panel.anchor_top = 1.0
	_meter_panel.anchor_bottom = 1.0
	_meter_panel.offset_left = 16
	_meter_panel.offset_bottom = -44
	_meter_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# prompt card (bottom centre)
	var prompt := prompt_label.get_parent() as Control
	_prompt_card = UiStyle.panel(UiStyle.ACCENT, 12)
	_prompt_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_card.anchor_left = 0.5
	_prompt_card.anchor_right = 0.5
	_prompt_card.anchor_top = 1.0
	_prompt_card.anchor_bottom = 1.0
	_prompt_card.offset_left = -240
	_prompt_card.offset_right = 240
	_prompt_card.offset_bottom = -110
	_prompt_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt.get_parent().remove_child(prompt)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_prompt_card.add_child(prompt)
	prompt_label.add_theme_font_override("font", UiStyle.font_head(false))
	prompt_label.add_theme_font_size_override("font_size", 22)
	add_child(_prompt_card)
	# hints + announcements
	help_label.add_theme_font_size_override("font_size", 15)
	help_label.add_theme_color_override("font_color", UiStyle.DIM)
	help_label.add_theme_constant_override("outline_size", 4)
	help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_label.anchor_left = 0.0
	help_label.anchor_right = 1.0
	help_label.offset_left = 0
	help_label.offset_right = 0
	announce_label.add_theme_font_override("font", UiStyle.font_head(true))
	announce_label.add_theme_font_size_override("font_size", 38)
	announce_label.add_theme_color_override("font_color", UiStyle.ACCENT)
	announce_label.add_theme_constant_override("outline_size", 10)
	announce_label.offset_left = -500
	announce_label.offset_right = 500
	announce_label.offset_top = 120
	announce_label.offset_bottom = 170
	var cross := %Crosshair as ColorRect
	cross.color = Color(1, 1, 1, 0.7)
	_build_end_screen()
	_build_pause()


func _mode_color() -> Color:
	return [UiStyle.MONSTER, UiStyle.ACCENT, UiStyle.SURVIVOR][Game.mode]


func _build_end_screen() -> void:
	end_panel = Control.new()
	end_panel.name = "EndScreen"
	end_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	end_panel.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.016, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	end_panel.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	end_panel.add_child(cc)
	var p := UiStyle.panel(UiStyle.ACCENT, 26)
	p.name = "Card"
	p.custom_minimum_size = Vector2(1060, 0)
	cc.add_child(p)
	var v := UiStyle.vbox(10)
	p.add_child(v)
	result_label = UiStyle.label("", 54, UiStyle.TEXT, UiStyle.font_head(true))
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(result_label)
	_result_sub = UiStyle.label("", 18, UiStyle.DIM)
	_result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_result_sub)
	v.add_child(UiStyle.rule())
	var cols := UiStyle.hbox(26)
	v.add_child(cols)
	var lv := UiStyle.vbox(6)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_child(UiStyle.section("What they learned"))
	stats_label = RichTextLabel.new()
	stats_label.bbcode_enabled = true
	stats_label.fit_content = true
	stats_label.scroll_active = false
	stats_label.custom_minimum_size = Vector2(480, 0)
	stats_label.add_theme_font_size_override("normal_font_size", 16)
	stats_label.add_theme_font_size_override("bold_font_size", 16)
	lv.add_child(stats_label)
	cols.add_child(lv)
	var rv := UiStyle.vbox(6)
	rv.add_child(UiStyle.section("Scoreboard on this map"))
	end_winrate = WIN_RATE_SCENE.instantiate()
	rv.add_child(end_winrate)
	cols.add_child(rv)
	v.add_child(UiStyle.rule())
	var row := UiStyle.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var again := UiStyle.button("BACK TO ROOM  (Enter)" if Game.lobby_match else "PLAY AGAIN  (Enter)", true)
	again.pressed.connect(func() -> void: Game.rematch())
	var menu := UiStyle.button("LEAVE ROOM" if Game.lobby_match else "MAIN MENU  (Esc)")
	menu.pressed.connect(func() -> void: Game.go_to_menu())
	row.add_child(again)
	row.add_child(menu)
	v.add_child(row)
	add_child(end_panel)


func _build_pause() -> void:
	_pause_root = Control.new()
	_pause_root.name = "Pause"
	_pause_root.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.016, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.add_child(cc)
	_pause_panel = UiStyle.panel(UiStyle.ACCENT, 28)
	_pause_panel.custom_minimum_size = Vector2(560, 0)
	cc.add_child(_pause_panel)
	var v := UiStyle.vbox(10)
	_pause_panel.add_child(v)
	v.add_child(UiStyle.heading("Paused", 54))
	_pause_sub = UiStyle.label("", 18, UiStyle.DIM)
	v.add_child(_pause_sub)
	v.add_child(UiStyle.rule())
	var resume := UiStyle.button("RESUME  (Esc)", true)
	resume.pressed.connect(func() -> void: show_pause(false))
	v.add_child(resume)
	var restart := UiStyle.button("BACK TO ROOM" if Game.lobby_match else "RESTART MATCH")
	restart.pressed.connect(func() -> void: Game.rematch())
	v.add_child(restart)
	var sett := UiStyle.button("SETTINGS")
	sett.pressed.connect(func() -> void:
		_pause_panel.visible = false
		_settings.open())
	v.add_child(sett)
	if Game.lobby_match and Game.net.is_server():
		# item 42: the host can always end a lobby match (the only end with no survivors / no monsters)
		var endm := UiStyle.button("END MATCH")
		endm.pressed.connect(func() -> void:
			show_pause(false)
			world.host_end_match())
		v.add_child(endm)
	var menu := UiStyle.button("QUIT TO MAIN MENU")
	menu.pressed.connect(func() -> void: Game.go_to_menu())
	v.add_child(menu)
	v.add_child(UiStyle.section("Controls"))
	var h := UiStyle.hint(HELP[Game.mode].replace("  ·  ", "\n"), 15)
	v.add_child(h)
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(func() -> void: _pause_panel.visible = true)
	cc.add_child(_settings)
	add_child(_pause_root)


# ------------------------------------------------------------------ pause
func is_paused() -> bool:
	return _pause_root != null and _pause_root.visible


func toggle_pause() -> void:
	show_pause(not is_paused())


## Pause menu (also used by tools/ui_shots.gd). Pauses the match (the AIs and the clock stop).
func show_pause(on: bool) -> void:
	if _pause_root == null or (on and world.run_over):
		return
	_pause_root.visible = on
	_pause_panel.visible = true
	_settings.visible = false
	get_tree().paused = on
	if on:
		var parts: Array[String] = [Game.map_name().get_slice(" (", 0), MODE_TAG[Game.mode].capitalize()]
		var clk := _clock()
		if clk != "":
			parts.append(clk)
		_pause_sub.text = "  ·  ".join(parts)
		Game.use_menu_mouse()
	elif world.run_over or world.player_actor() == null:
		# end screen calls show_pause(false) to close the pause menu — do not recapture the cursor
		Game.use_menu_mouse()
	else:
		Game.use_play_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if is_paused() and event.is_action_pressed("back_to_menu") and not _settings.visible:
		get_viewport().set_input_as_handled()
		show_pause(false)


func _clock() -> String:
	return _timer_text(true)


## Timer chip / pause / status line. Styles: countdown (default, then 666 in Blood Moon),
## elapsed (counts up, still 666 in Blood Moon), hidden (blank; chip is hidden).
func _timer_text(pause_suffix := false) -> String:
	var style := str(Game.settings.get("timer_style", "countdown"))
	if style == "hidden":
		return ""
	if world.blood_moon:
		return "666"
	if style == "elapsed":
		var t := maxi(0, int(world.time))
		return "%d:%02d" % [t / 60, t % 60]
	var left := maxf(0.0, world.rules.round_time - world.time)
	var s := "%d:%02d" % [int(left) / 60, int(left) % 60]
	return s + " left" if pause_suffix else s


# ------------------------------------------------------------------ watch live
func _build_watch_bar() -> void:
	help_label.text = "WATCHING LIVE (AI vs AI)  ·  Tab / V or the button: switch monster / survivor eyes  ·  R reveal  ·  1-4 speed  ·  close the window to stop watching (training keeps going)"
	UiStyle.set_chip(_mode_chip, "WATCH LIVE", UiStyle.ACCENT)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.ACCENT, 10))
	bar.name = "WatchBar"
	var hb := UiStyle.hbox(14)
	bar.add_child(hb)
	watch_label = UiStyle.label("", 26, UiStyle.TEXT, UiStyle.font_head(true))
	watch_button = UiStyle.button("Switch POV  [Tab / V]")
	watch_button.focus_mode = Control.FOCUS_NONE  # Tab must reach the game, not move UI focus
	watch_button.pressed.connect(func() -> void: world.toggle_watch_pov())
	hb.add_child(watch_label)
	hb.add_child(watch_button)
	bar.position.y = 16.0
	add_child(bar)
	_update_watch_bar()


func _update_watch_bar() -> void:
	if watch_label == null:
		return
	var side := world.viewer_side()
	watch_label.text = "Watching: " + ("Monster" if side == "hunter" else ("Survivor" if side == "survivor" else "Overview"))
	watch_label.add_theme_color_override("font_color", UiStyle.MONSTER.lightened(0.25) if side == "hunter" else UiStyle.SURVIVOR.lightened(0.25))
	var bar := watch_label.get_parent().get_parent() as Control
	bar.position.x = (get_viewport().get_visible_rect().size.x - bar.size.x) * 0.5


func announce(text: String) -> void:
	announce_label.text = text
	_announce_until = Time.get_ticks_msec() / 1000.0 + announce_time


# ------------------------------------------------------------------ per frame
func _process(_delta: float) -> void:
	if world == null:
		return
	_update_watch_bar()
	_update_hit_marker()
	if overlay_winrate:
		overlay_winrate.visible = Game.show_winrate_overlay and not end_panel.visible and not is_paused()
		overlay_winrate.position.x = get_viewport().get_visible_rect().size.x - overlay_winrate.size.x - 16.0
	var s := world.survivor
	var h := world.hunter
	var found := 0
	for o in world.objectives:
		if o.kind == Objective.Kind.PANEL and o.active and o.discovered:
			found += 1
	var left := maxf(0.0, world.rules.round_time - world.time)
	var time_txt := _timer_text()
	var obj := "Power %s  |  Key %s  |  Hacks %d/%d%s" % [
		"ON" if world.power_on else "off", "YES" if s.has_keycard else "-",
		world.hacks_done, world.rules.hacks_required, (" (%d found)" % found) if found > 0 else ""]
	if time_txt != "":
		obj += "  |  " + time_txt
	objectives_label.text = obj
	UiStyle.set_chip(_chip_power, "POWER ON" if world.power_on else "POWER OFF", UiStyle.GOOD if world.power_on else UiStyle.MONSTER.lightened(0.15))
	UiStyle.set_chip(_chip_key, "KEYCARD ✓" if s.has_keycard else "KEYCARD -", UiStyle.GOOD if s.has_keycard else UiStyle.DIM)
	var hacks_done: bool = world.hacks_done >= world.rules.hacks_required
	UiStyle.set_chip(_chip_hacks, "HACKS %d/%d%s" % [world.hacks_done, world.rules.hacks_required, (" · %d found" % found) if found > 0 else ""], UiStyle.GOOD if hacks_done else (UiStyle.ACCENT if world.hacks_done > 0 else UiStyle.DIM))
	_chip_time.visible = time_txt != ""
	if time_txt != "":
		UiStyle.set_chip(_chip_time, time_txt, UiStyle.MONSTER.lightened(0.2) if (left < 30.0 or world.blood_moon) else UiStyle.TEXT)
	var lines: Array[String] = []
	if Game.player_is_hunter() or Game.is_spectate():
		var hs := "x%.2f" % (h.current_speed / h.stats.base_speed if h.current_speed > 0.0 else 0.0)
		match h.dash_state:
			Hunter.DashState.WINDUP: hs += "  WIND-UP %.1fs" % h.dash_timer
			Hunter.DashState.DASHING: hs += "  DASH!"
			_:
				var cd: float = h.dash_cooldown_left()
				hs += ("  dash %.0fs" % cd) if cd > 0.0 else "  dash ready [Space]"
		hs += "  stamina %d%%%s" % [roundi(h.stamina * 100.0), " SPRINT" if h.sprinting else (" LOCKED" if h.stamina_locked else "")]
		if h.stooped:
			hs += "  stooping"
		if h.stun_left > 0.0:
			hs += " STUNNED"
		lines.append(("Monster " if Game.is_spectate() else "Momentum ") + hs)
	if Game.player_is_survivor() or Game.is_spectate():
		var parts: Array[String] = []
		parts.append("crouched" if s.crouching else ("running" if s.running else "walking"))
		parts.append("torch on" if s.flashlight_on else "torch off")
		var hst := hide_status(s)
		if hst != "":
			parts.append(hst)
		if s.exposed:
			parts.append("EXPOSED")
		lines.append(("Survivor: " if Game.is_spectate() else "") + "  ·  ".join(parts))
	status_label.text = "\n".join(lines)
	status_label.visible = not lines.is_empty()
	_update_meter(s, h)
	announce_label.visible = Time.get_ticks_msec() / 1000.0 < _announce_until
	# control hints fade away after a few seconds (Settings > Show control hints)
	var since := Time.get_ticks_msec() / 1000.0 - _started_at
	var hs_t: float = world.rules.hud_help_seconds
	var help_a := 1.0 if hs_t <= 0.0 else clampf((hs_t - since) / 1.5, 0.0, 1.0)
	if not bool(Game.settings.get("help_hints", true)):
		help_a = 0.0
	help_label.modulate.a = 0.0 if end_panel.visible or is_paused() else help_a
	_top.visible = not end_panel.visible
	_meter_panel.visible = not end_panel.visible
	_update_hearing_cue()

	# interaction prompt
	var p: Actor = world.player_actor()
	prompt_label.text = ""
	progress.visible = false
	if p and not world.run_over:
		var target: Node = p.interact_target if p.interacting else p.nearest_interactable()
		if target:
			var reason: String = target.interact_block_reason(p)
			prompt_label.text = ("[E]  " + target.interact_label(p)) if reason == "" else reason
			prompt_label.add_theme_color_override("font_color", UiStyle.TEXT if reason == "" else UiStyle.DIM)
			if p.interacting:
				progress.visible = true
				progress.value = p.interact_fraction() * 100.0
	_prompt_card.visible = prompt_label.text != ""
	debug_label.visible = Game.debug_ai
	if Game.debug_ai:
		var t := ""
		if h.brain:
			t += "Hunter AI: " + h.brain.debug_text + "\n"
		if s.brain:
			t += "Survivor AI: " + s.brain.debug_text
		debug_label.text = t


## Bottom-left bar: the survivor's speed meter (start -> max over the ramp), or the monster's
## momentum with the dash cooldown. Spectate shows the survivor meter.
func _update_meter(s: Survivor, h: Hunter) -> void:
	if Game.player_is_hunter():
		if _hurt_flash:
			_hurt_flash.color.a = 0.0
		var cd: float = h.dash_cooldown_left()
		if h.dash_state == Hunter.DashState.WINDUP or h.dash_state == Hunter.DashState.DASHING or cd <= 0.0:
			_meter_name.text = "DASH READY" if cd <= 0.0 and h.dash_state == Hunter.DashState.IDLE else "DASH"
			_meter_bar.value = 100.0
		else:
			_meter_name.text = "DASH RECHARGING"
			_meter_bar.value = 100.0 * (1.0 - cd / maxf(0.01, h.stats.dash_cooldown))
		_meter_val.text = "%.1f m/s%s" % [h.current_speed, "  SPRINT" if h.sprinting else ""]
		_meter_bar.add_theme_stylebox_override("fill", _fill(UiStyle.MONSTER if cd > 0.0 else UiStyle.ACCENT))
		# sprint stamina: amber, red + flashing while locked out (ran dry, back at 30 %)
		_stam_row.visible = true
		_stam_bar.value = 100.0 * h.stamina
		var flash := 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.008))
		if h.stamina_locked:
			_stam_name.text = "SPRINT LOCKED"
			_stam_name.add_theme_color_override("font_color", UiStyle.MONSTER)
			_stam_bar.add_theme_stylebox_override("fill", _fill(UiStyle.MONSTER))
			_stam_row.modulate.a = flash
		else:
			_stam_name.text = "SPRINTING" if h.sprinting else "STAMINA"
			_stam_name.add_theme_color_override("font_color", UiStyle.ACCENT if h.sprinting else UiStyle.DIM)
			_stam_bar.add_theme_stylebox_override("fill", _fill(Color(0.95, 0.72, 0.25)))
			_stam_row.modulate.a = 1.0
		# attack / duct readout
		_atk_label.visible = true
		var bits: Array[String] = []
		var acd: float = h.attack_cooldown_left() if h.has_method("attack_cooldown_left") else 0.0
		if h.attack_phase != 0:
			bits.append("ATTACKING")
		elif acd > 0.0:
			bits.append("ATK %.1fs" % acd)
		else:
			bits.append("LMB swing  ·  Q stomp")
		if h.duct_state != 0:
			bits.append("IN DUCT" if h.duct_state == Hunter.DuctState.TRAVELING else ("EXIT!" if h.duct_state == Hunter.DuctState.WARNING else "DUCT"))
		elif h.has_method("can_enter_duct") and h.can_enter_duct() and h.interact_choice != null and h.interact_choice.is_in_group("ceiling_vents"):
			bits.append("E climb duct")
		_atk_label.text = "  ·  ".join(bits)
		_hp_row.visible = false
	else:
		_stam_row.visible = false
		_atk_label.visible = false
		_hp_row.visible = true
		var m := s.speed_multiplier()
		_meter_name.text = "SPEED METER"
		_meter_bar.value = 100.0 * s.speed_meter_t()
		_meter_val.text = "x%.2f" % m
		_meter_bar.add_theme_stylebox_override("fill", _fill(UiStyle.SURVIVOR))
		var mx: float = s.stats.max_health if s.stats else 100.0
		_hp_bar.max_value = mx
		_hp_bar.value = s.health
		_hp_name.text = "HEALTH %d" % int(round(s.health))
		var col := UiStyle.GOOD if s.health > 60.0 else (UiStyle.ACCENT if s.health > 30.0 else UiStyle.MONSTER)
		_hp_bar.add_theme_stylebox_override("fill", _fill(col))
		if _hurt_flash:
			var age := world.time - s.last_hurt_time if s.last_hurt_time > 0.0 else 99.0
			_hurt_flash.color.a = 0.45 * clampf(1.0 - age / 0.28, 0.0, 1.0) if age < 0.28 else 0.0


var _fills := {}


func _fill(c: Color) -> StyleBoxFlat:
	if not _fills.has(c):
		_fills[c] = UiStyle.box(c, Color(0, 0, 0, 0), 0, 2, Vector4(0, 0, 0, 0))
	return _fills[c]


## Hiding limit readout for the survivor HUD.
func hide_status(s: Survivor) -> String:
	if s.hide_cover != null:
		if s.hide_exhausted:
			return "COVER BLOWN - move!"
		return "HIDDEN %.1fs left" % s.hide_time_left()
	if s.hide_cooldown_left > 0.0:
		return "hide in %.0fs" % ceilf(s.hide_cooldown_left)
	return ""


func show_result(result: String, info: Dictionary) -> void:
	show_pause(false)
	Game.use_menu_mouse()  # after show_pause: the end-screen buttons need a visible cursor
	end_panel.visible = true
	var col := UiStyle.ACCENT
	match result:
		"hunter":
			result_label.text = "CAUGHT"
			col = UiStyle.MONSTER
		"survivor":
			result_label.text = "ESCAPED"
			col = UiStyle.SURVIVOR
		"ended":
			result_label.text = "MATCH ENDED"
		_:
			result_label.text = "TIME UP"
	result_label.add_theme_color_override("font_color", col.lightened(0.15))
	for c in end_panel.find_children("Card", "PanelContainer", true, false):
		((c as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat).border_color = col
	var who: String = {"hunter": "The monster wins", "survivor": "The survivor wins - out through the %s exit" % info.get("exit", "?"),
		"ended": "The host ended the match"}.get(result, "The survivor never got out")
	var d: float = info.get("duration", 0.0)
	_result_sub.text = "%s  ·  %s  ·  %d:%02d  ·  monster wall hits %d  ·  monster sprinted %.0f s (%d bursts, ran dry %d)" % [who, Game.map_name().get_slice(" (", 0), int(d) / 60, int(d) % 60, info.get("wall_hits", 0), float(info.get("sprint_time", 0.0)), int(info.get("sprints", 0)), int(info.get("stamina_lockouts", 0))]
	var t := ""
	var refl: Array = info.get("reflections", [])
	for r in refl:
		var side := str(r.get("side", ""))
		var c := UiStyle.MONSTER.lightened(0.25) if side == "hunter" else UiStyle.SURVIVOR.lightened(0.25)
		t += "[color=#%s][b]%s[/b][/color]  %s\n\n" % [c.to_html(false), "MONSTER" if side == "hunter" else "SURVIVOR", str(r.get("text", ""))]
	t += "[color=#%s]Rewards: monster %+.1f, survivor %+.1f[/color]" % [UiStyle.DIM.to_html(false), info.get("hunter_reward", 0.0), info.get("survivor_reward", 0.0)]
	if Game.is_spectate():
		t += "\n[color=#%s]Next run starts automatically...[/color]" % UiStyle.ACCENT.to_html(false)
	stats_label.text = t
	if end_winrate:
		end_winrate.refresh()


## Who the hearing cue is for: the human's actor, or whoever's eyes the spectator is behind.
func _cue_listener() -> Actor:
	var p: Actor = world.player_actor()
	if p:
		return p
	match world.viewer_side():
		"survivor": return world.survivor
		"hunter": return world.hunter
	return null


## Soft edge glow per heard quadrant; opacity = loudness (close/mid), fading out. Nothing when silent.
func _update_hearing_cue() -> void:
	var r: GameRules = world.rules
	var listener := _cue_listener()
	for q in range(4):
		var rect := cue_rects[q] as CanvasItem
		var a := 0.0
		if r.hearing_cue_enabled and listener != null and not world.run_over:
			var age: float = world.time - float(listener.quadrant_flash[q])
			if age >= 0.0 and age < r.hearing_cue_fade_time:
				var k := 1.0 - age / r.hearing_cue_fade_time
				var loud: float = 1.0 if listener.quadrant_close[q] else r.hearing_cue_mid_factor
				a = r.hearing_cue_max_opacity * loud * k * k
		rect.visible = a > 0.003
		var m := rect.material as ShaderMaterial
		if m:
			m.set_shader_parameter("intensity", a)
			m.set_shader_parameter("glow_color", r.hearing_cue_color)
		var horiz := q == 0 or q == 2
		var c := rect as Control
		if horiz:
			if q == 0:
				c.anchor_bottom = r.hearing_cue_depth
			else:
				c.anchor_top = 1.0 - r.hearing_cue_depth
		else:
			if q == 3:
				c.anchor_right = r.hearing_cue_depth * 0.9
			else:
				c.anchor_left = 1.0 - r.hearing_cue_depth * 0.9


func on_blood_moon() -> void:
	announce("BLOOD MOON")


# ------------------------------------------------------------------ hit feedback
## Monster attacker: a hit marker (four red ticks around the crosshair, bigger + brighter on the
## blow that takes the survivor out) and a hit-confirm thud when one of ITS hits lands ("hurt"
## event with by == its key; host-decided, forwarded to clients by Net). Monster being hit: a
## floating number at the hit point (spawn_damage_number). Both are skipped headless / in workers.
var _hit_marker: Control
var _hit_marker_t := -10.0
var _hit_marker_kill := false
const HIT_MARKER_TIME := 0.35


func _exit_tree() -> void:
	if Game.events.event.is_connected(_on_feedback_event):
		Game.events.event.disconnect(_on_feedback_event)


func feedback_enabled() -> bool:
	return DisplayServer.get_name() != "headless" and Game.worker_id < 0


## The monster this screen is playing in first person (null when spectating / playing a survivor).
func _local_fp_hunter() -> Hunter:
	if world == null or not is_instance_valid(world) or world.camera_rig == null:
		return null
	var rig: CameraRig = world.camera_rig
	if rig.mode == CameraRig.Mode.FIRST_PERSON and rig.target is Hunter:
		return rig.target as Hunter
	return null


func _on_feedback_event(kind: String, data: Dictionary) -> void:
	if not feedback_enabled() or world == null or not is_instance_valid(world):
		return
	var h := _local_fp_hunter()
	match kind:
		"hurt":
			if h != null and h.net_key != "" and str(data.get("by", "")) == h.net_key:
				_show_hit_marker(float(data.get("hp", 1.0)) <= 0.0)
		"monster_hit":
			var mine := h != null and h.net_key == str(data.get("key", ""))
			if (mine or Game.is_spectate()) and data.get("pos") is Vector3:
				spawn_damage_number(data["pos"], str(data.get("text", "")), Color(1.0, 0.82, 0.25))
		"dummy_hit":
			# Test Range dummy (it updates its own HP / hit count): hit marker for the attacker and a
			# floating damage number for the attacker + spectators
			var by_me := h != null and h.net_key != "" and str(data.get("by", "")) == h.net_key
			if by_me:
				_show_hit_marker(float(data.get("hp", 1.0)) <= 0.0)
			if (by_me or Game.is_spectate()) and data.get("pos") is Vector3:
				spawn_damage_number(data["pos"], "-%d" % roundi(float(data.get("dmg", 0.0))), Color(1.0, 0.35, 0.3))


func _build_hit_marker() -> void:
	_hit_marker = Control.new()
	_hit_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hit_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hit_marker.z_index = 31
	_hit_marker.visible = false
	add_child(_hit_marker)
	_hit_marker.draw.connect(_draw_hit_marker)


func _show_hit_marker(kill: bool) -> void:
	_hit_marker_t = Time.get_ticks_msec() / 1000.0
	_hit_marker_kill = kill
	_hit_marker.visible = true
	_hit_marker.queue_redraw()


func _update_hit_marker() -> void:
	if _hit_marker == null or not _hit_marker.visible:
		return
	if Time.get_ticks_msec() / 1000.0 - _hit_marker_t > HIT_MARKER_TIME:
		_hit_marker.visible = false
	_hit_marker.queue_redraw()


func _draw_hit_marker() -> void:
	var age := Time.get_ticks_msec() / 1000.0 - _hit_marker_t
	var k := clampf(1.0 - age / HIT_MARKER_TIME, 0.0, 1.0)
	if k <= 0.0:
		return
	var c := _hit_marker.size * 0.5
	var pop := 1.0 + 0.6 * clampf(1.0 - age / 0.08, 0.0, 1.0)  # quick pop-out, then settle
	var big := 1.5 if _hit_marker_kill else 1.0
	var inner := 9.0 * pop * big
	var outer := 22.0 * pop * big
	var col := Color(1.0, 0.12, 0.08, k) if _hit_marker_kill else Color(1.0, 0.92, 0.9, k)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var d := Vector2(sx, sy).normalized()
			_hit_marker.draw_line(c + d * inner, c + d * outer, Color(0, 0, 0, k * 0.6), 5.0 * big, true)
			_hit_marker.draw_line(c + d * inner, c + d * outer, col, 3.0 * big, true)


## Floating number at a world point: billboarded, always on top, rises ~1 m and fades over 1 s.
func spawn_damage_number(pos: Vector3, text: String, color: Color) -> void:
	if not feedback_enabled() or world == null or not is_instance_valid(world) or text == "":
		return
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 44
	l.outline_size = 12
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.render_priority = 10
	l.outline_render_priority = 9
	l.shaded = false
	l.double_sided = true
	world.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", pos + Vector3(0, 1.0, 0), 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.45).set_delay(0.55)
	tw.tween_property(l, "outline_modulate:a", 0.0, 0.45).set_delay(0.55)
	tw.chain().tween_callback(l.queue_free)
