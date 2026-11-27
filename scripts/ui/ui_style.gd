class_name UiStyle
extends RefCounted
## One visual language for every screen (menu, setup, settings, HUD, pause, end screen, training):
## near-black steel panels with a thin border, condensed industrial headings (Barlow, SIL OFL,
## art/fonts), hazard-amber accent, monster red / survivor blue. apply_global() restyles Godot's
## default theme at runtime (no project.godot / .tscn edits); the helpers build styled widgets.

const BG := Color(0.027, 0.035, 0.047)
const PANEL := Color(0.055, 0.067, 0.085, 0.94)
const PANEL_HI := Color(0.09, 0.105, 0.13, 0.97)
const BORDER := Color(0.2, 0.235, 0.28)
const TEXT := Color(0.86, 0.88, 0.9)
const DIM := Color(0.56, 0.6, 0.65)
const ACCENT := Color(0.96, 0.66, 0.16)  # hazard amber
const MONSTER := Color(0.9, 0.26, 0.2)
const SURVIVOR := Color(0.3, 0.66, 0.95)
const GOOD := Color(0.38, 0.84, 0.55)

static var _font_body: Font
static var _font_bold: Font
static var _font_head: Font
static var _font_head_bold: Font
static var _applied := false


static func font_body() -> Font:
	if _font_body == null:
		_font_body = _load_font("res://art/fonts/Barlow-Regular.ttf")
	return _font_body


static func font_bold() -> Font:
	if _font_bold == null:
		_font_bold = _load_font("res://art/fonts/Barlow-SemiBold.ttf")
	return _font_bold


## Condensed caps for titles / section heads (slightly tracked out).
static func font_head(bold := true) -> Font:
	if bold and _font_head_bold != null:
		return _font_head_bold
	if not bold and _font_head != null:
		return _font_head
	var base := _load_font("res://art/fonts/BarlowCondensed-Bold.ttf" if bold else "res://art/fonts/BarlowCondensed-SemiBold.ttf")
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = 2 if bold else 1
	if bold:
		_font_head_bold = fv
	else:
		_font_head = fv
	return fv


static func _load_font(path: String) -> Font:
	var f := load(path) as Font
	return f if f != null else ThemeDB.fallback_font


static func box(bg: Color, border := Color(0, 0, 0, 0), bw := 0, radius := 3, pad := Vector4(14, 8, 14, 8)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.anti_aliasing = true
	return s


static func panel_box(accent := Color(0, 0, 0, 0), pad := 18.0) -> StyleBoxFlat:
	var s := box(PANEL, BORDER, 1, 4, Vector4(pad, pad, pad, pad))
	if accent.a > 0.0:
		s.border_color = accent
		s.border_width_top = 3
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 10
	return s


## Restyle Godot's default theme once (runtime only; the editor is untouched).
static func apply_global() -> void:
	if _applied:
		return
	_applied = true
	var t := ThemeDB.get_default_theme()
	if t == null:
		return
	t.default_font = font_body()
	t.default_font_size = 17
	# buttons (Button, OptionButton, MenuButton share the look)
	for cls in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", cls, box(Color(0.1, 0.118, 0.145), BORDER, 1, 3, Vector4(16, 9, 16, 9)))
		t.set_stylebox("hover", cls, box(Color(0.15, 0.17, 0.2), ACCENT.darkened(0.25), 1, 3, Vector4(16, 9, 16, 9)))
		t.set_stylebox("pressed", cls, box(ACCENT.darkened(0.55), ACCENT, 1, 3, Vector4(16, 9, 16, 9)))
		t.set_stylebox("disabled", cls, box(Color(0.07, 0.08, 0.095), Color(0.14, 0.16, 0.18), 1, 3, Vector4(16, 9, 16, 9)))
		t.set_stylebox("focus", cls, box(Color(0, 0, 0, 0), ACCENT, 1, 3))
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(0.4, 0.43, 0.46))
		t.set_font("font", cls, font_bold())
	t.set_stylebox("hover_pressed", "Button", box(ACCENT.darkened(0.45), ACCENT, 1, 3, Vector4(16, 9, 16, 9)))
	# check boxes / buttons
	for cls in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 3, Vector4(4, 4, 4, 4)))
		t.set_stylebox("hover", cls, box(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 0, 3, Vector4(4, 4, 4, 4)))
		t.set_stylebox("pressed", cls, box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 3, Vector4(4, 4, 4, 4)))
		t.set_stylebox("hover_pressed", cls, box(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 0, 3, Vector4(4, 4, 4, 4)))
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)
	# panels / popups / tooltips
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "Panel", panel_box())
	t.set_stylebox("panel", "PopupMenu", box(PANEL_HI, BORDER, 1, 3, Vector4(6, 6, 6, 6)))
	t.set_stylebox("hover", "PopupMenu", box(ACCENT.darkened(0.5), Color(0, 0, 0, 0), 0, 2))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "TooltipPanel", box(PANEL_HI, BORDER, 1, 3))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("panel", "AcceptDialog", panel_box(ACCENT))
	t.set_stylebox("embedded_border", "Window", panel_box(ACCENT))
	t.set_color("title_color", "Window", TEXT)
	# sliders / progress
	t.set_stylebox("slider", "HSlider", box(Color(0.16, 0.18, 0.21), Color(0, 0, 0, 0), 0, 2, Vector4(0, 3, 0, 3)))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT.darkened(0.2), Color(0, 0, 0, 0), 0, 2, Vector4(0, 3, 0, 3)))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, Color(0, 0, 0, 0), 0, 2, Vector4(0, 3, 0, 3)))
	t.set_stylebox("background", "ProgressBar", box(Color(0, 0, 0, 0.55), BORDER, 1, 2, Vector4(0, 0, 0, 0)))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, Color(0, 0, 0, 0), 0, 2, Vector4(0, 0, 0, 0)))
	t.set_color("font_color", "ProgressBar", Color.WHITE)
	# text
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	t.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.05, 0.06), BORDER, 1, 3))
	t.set_stylebox("focus", "LineEdit", box(Color(0.04, 0.05, 0.06), ACCENT, 1, 3))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("normal_font", "RichTextLabel", font_body())
	t.set_font("bold_font", "RichTextLabel", font_bold())
	# scrollbars
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.25), Color(0, 0, 0, 0), 0, 3, Vector4(3, 0, 3, 0)))
	t.set_stylebox("grabber", "VScrollBar", box(Color(0.3, 0.33, 0.37), Color(0, 0, 0, 0), 0, 3, Vector4(3, 0, 3, 0)))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(ACCENT.darkened(0.2), Color(0, 0, 0, 0), 0, 3, Vector4(3, 0, 3, 0)))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, Color(0, 0, 0, 0), 0, 3, Vector4(3, 0, 3, 0)))
	t.set_stylebox("separator", "HSeparator", box(BORDER, Color(0, 0, 0, 0), 0, 0, Vector4(0, 0, 0, 0)))
	t.set_constant("separation", "HSeparator", 12)


# ------------------------------------------------------------------ widget helpers
static func label(text: String, size := 17, color := TEXT, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font != null:
		l.add_theme_font_override("font", font)
	return l


static func heading(text: String, size := 24, color := TEXT) -> Label:
	return label(text.to_upper(), size, color, font_head(true))


## Small amber caps label above a group of controls.
static func section(text: String) -> Label:
	return label(text.to_upper(), 15, ACCENT, font_head(false))


static func hint(text: String, size := 14) -> Label:
	var l := label(text, size, DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, primary := false, tint := ACCENT) -> Button:
	var b := Button.new()
	b.text = text
	if primary:
		b.add_theme_font_override("font", font_head(true))
		b.add_theme_font_size_override("font_size", 24)
		b.add_theme_stylebox_override("normal", box(tint.darkened(0.35), tint, 1, 3, Vector4(22, 12, 22, 12)))
		b.add_theme_stylebox_override("hover", box(tint.darkened(0.15), tint.lightened(0.3), 1, 3, Vector4(22, 12, 22, 12)))
		b.add_theme_stylebox_override("pressed", box(tint.darkened(0.5), tint, 1, 3, Vector4(22, 12, 22, 12)))
		b.add_theme_color_override("font_color", Color(0.05, 0.05, 0.06))
		b.add_theme_color_override("font_hover_color", Color(0.02, 0.02, 0.03))
		b.add_theme_color_override("font_focus_color", Color(0.02, 0.02, 0.03))
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
	return b


static func panel(accent := Color(0, 0, 0, 0), pad := 18.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_box(accent, pad))
	return p


static func vbox(sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


## Segmented choice (one of N): returns the HBox; `on_pick(i)` is called on change.
static func segmented(options: Array, selected: int, on_pick: Callable, tints: Array = []) -> HBoxContainer:
	var row := hbox(0)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		var tint: Color = tints[i] if i < tints.size() else ACCENT
		var r_l := 4 if i == 0 else 0
		var r_r := 4 if i == options.size() - 1 else 0
		var n := box(Color(0.08, 0.095, 0.115), BORDER, 1, 0, Vector4(12, 9, 12, 9))
		var h := box(Color(0.13, 0.15, 0.18), BORDER, 1, 0, Vector4(12, 9, 12, 9))
		var p := box(tint.darkened(0.55), tint, 2, 0, Vector4(12, 9, 12, 9))
		for s in [n, h, p]:
			s.corner_radius_top_left = r_l
			s.corner_radius_bottom_left = r_l
			s.corner_radius_top_right = r_r
			s.corner_radius_bottom_right = r_r
		b.add_theme_stylebox_override("normal", n)
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("pressed", p)
		b.add_theme_stylebox_override("hover_pressed", p)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_color", DIM)
		b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		b.pressed.connect(func() -> void: on_pick.call(i))
		row.add_child(b)
	return row


## Coloured status chip (HUD): small rounded box with a caps label; returns the Label.
static func chip(text: String, color := DIM) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color(0.02, 0.025, 0.03, 0.72), color.darkened(0.2), 1, 3, Vector4(10, 3, 10, 3)))
	var l := label(text, 16, color, font_head(false))
	l.name = "Text"
	p.add_child(l)
	return p


static func set_chip(p: PanelContainer, text: String, color: Color) -> void:
	var l := p.get_node("Text") as Label
	if l.text != text:
		l.text = text
	l.add_theme_color_override("font_color", color)
	(p.get_theme_stylebox("panel") as StyleBoxFlat).border_color = color.darkened(0.2)


## Thin amber rule.
static func rule(color := BORDER, h := 1) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
