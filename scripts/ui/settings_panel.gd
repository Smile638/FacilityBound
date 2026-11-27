class_name SettingsPanel
extends PanelContainer
## Settings screen (main menu + pause menu). Comfort / presentation only (Game.settings); every
## change applies live and is saved to user://facilitybound_settings.cfg.

signal closed

var _value_labels := {}
var _toggles := {}  # key -> CheckButton
var _sliders := {}  # key -> HSlider
var _slider_fmt := {}  # key -> format string ("pct" or printf)
var _choices := {}  # key -> HBoxContainer (segmented buttons)
var _choice_vals := {}  # key -> Array of stored values


func _ready() -> void:
	add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.ACCENT, 26))
	custom_minimum_size = Vector2(720, 0)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var v := UiStyle.vbox(8)
	add_child(v)
	v.add_child(UiStyle.heading("Settings", 34))
	v.add_child(UiStyle.hint("Comfort and presentation only - nothing here changes the AIs or the balance. Saved automatically."))
	var cols := UiStyle.hbox(34)
	v.add_child(cols)
	var left := UiStyle.vbox(8)
	var right := UiStyle.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	cols.add_child(right)
	left.add_child(UiStyle.section("Video"))
	left.add_child(_toggle("Fullscreen  (F11)", "fullscreen"))
	left.add_child(_toggle("V-Sync", "vsync"))
	left.add_child(_toggle("Shadows", "shadows"))
	left.add_child(_choice("Frame rate cap", "max_fps", [0, 30, 60, 120, 144], ["Unlimited", "30", "60", "120", "144"]))
	left.add_child(_slider("Field of view", "fov", 60, 100, 1, "%d°"))
	left.add_child(UiStyle.section("Controls"))
	left.add_child(_slider("Mouse sensitivity", "mouse_sens", 0.2, 3.0, 0.05, "x%.2f"))
	left.add_child(_toggle("Invert mouse Y", "invert_y"))
	right.add_child(UiStyle.section("HUD"))
	right.add_child(_toggle("Hearing cue (screen-edge glow)", "hearing_cue"))
	right.add_child(_toggle("Show control hints", "help_hints"))
	right.add_child(_toggle("Win-rate overlay  (F3)", "winrate_overlay"))
	right.add_child(_choice("Timer display", "timer_style", ["countdown", "elapsed", "hidden"], ["Countdown", "Elapsed", "Hidden"]))
	v.add_child(UiStyle.rule())
	var row := UiStyle.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var done := UiStyle.button("DONE", true)
	done.pressed.connect(close)
	row.add_child(done)
	v.add_child(row)
	if not Game.settings_changed.is_connected(_sync_controls):
		Game.settings_changed.connect(_sync_controls)


func open() -> void:
	_sync_controls()
	visible = true


func close() -> void:
	Game.save_settings()
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("back_to_menu"):
		get_viewport().set_input_as_handled()
		close()


func _put(key: String, value: Variant) -> void:
	Game.settings[key] = value
	Game.apply_settings()


func _sync_controls() -> void:
	for key in _toggles:
		_toggles[key].set_pressed_no_signal(bool(Game.settings.get(key, false)))
	for key in _sliders:
		var s: HSlider = _sliders[key]
		var x := float(Game.settings.get(key, s.min_value))
		s.set_value_no_signal(x)
		_show_slider(key, x)
	for key in _choices:
		_sync_choice(key)


func _show_slider(key: String, x: float) -> void:
	var val_l: Label = _value_labels.get(key)
	if val_l == null:
		return
	var fmt: String = _slider_fmt.get(key, "pct")
	val_l.text = ("%d%%" % roundi(x * 100.0)) if fmt == "pct" else (fmt % x)


func _choice(text: String, key: String, values: Array, labels: Array) -> VBoxContainer:
	var box := UiStyle.vbox(2)
	box.add_child(UiStyle.label(text, 16))
	var cur: Variant = Game.settings.get(key, values[0])
	var idx := _choice_index(values, cur)
	var row := UiStyle.segmented(labels, idx, func(i: int) -> void: _put(key, values[i]))
	_choices[key] = row
	_choice_vals[key] = values
	box.add_child(row)
	return box


func _choice_index(values: Array, cur: Variant) -> int:
	for i in values.size():
		var v: Variant = values[i]
		if v == cur:
			return i
		# ConfigFile may reload integers as floats (60 vs 60.0).
		if typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(cur) in [TYPE_INT, TYPE_FLOAT] and int(round(float(v))) == int(round(float(cur))):
			return i
		if str(v) == str(cur):
			return i
	return 0


func _sync_choice(key: String) -> void:
	var values: Array = _choice_vals.get(key, [])
	if values.is_empty():
		return
	var idx := _choice_index(values, Game.settings.get(key, values[0]))
	var row: HBoxContainer = _choices[key]
	var i := 0
	for child in row.get_children():
		if child is Button:
			(child as Button).set_pressed_no_signal(i == idx)
			i += 1


func _toggle(text: String, key: String) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = bool(Game.settings.get(key, false))
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(on: bool) -> void: _put(key, on))
	_toggles[key] = c
	return c


func _slider(text: String, key: String, lo: float, hi: float, step: float, fmt: String) -> VBoxContainer:
	var box := UiStyle.vbox(2)
	var top := UiStyle.hbox(6)
	var name_l := UiStyle.label(text, 16)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val_l := UiStyle.label("", 16, UiStyle.ACCENT, UiStyle.font_bold())
	top.add_child(name_l)
	top.add_child(val_l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Game.settings.get(key, lo))
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(0, 22)
	_value_labels[key] = val_l
	_sliders[key] = s
	_slider_fmt[key] = fmt
	_show_slider(key, s.value)
	s.value_changed.connect(func(x: float) -> void:
		_show_slider(key, x)
		_put(key, x))
	box.add_child(top)
	box.add_child(s)
	return box
