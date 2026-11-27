extends Control
## The room screen (item 40) - replaces the old Match Setup panel. Built in code (UiStyle).
##   left : slots (survivor / monster + spectators), join requests, host tools, ready / start
##   right: the settings sheet in tabs (Match, Monster, Survivor, AI, Experimental). Every row has a
##          reset button and is highlighted when it differs from the default; each tab has Reset tab.
##   top  : "N changes" counter (click = list), Reset all, Leave.
## Only the controlling host can edit; everyone else sees the same sheet read-only and can only
## request a slot / spectate and change their own Ready. All actions go through Game.lobby.request().

const SettingsSheet := preload("res://scripts/lobby/settings_sheet.gd")
var lobby: Node
var _rows := {}            # id -> {panel, ctl, val, reset}
var _slots_box: VBoxContainer
var _spec_box: VBoxContainer
var _host_box: VBoxContainer
var _me_box: HBoxContainer
var _counter: Button
var _invite: Button
var _reset_all: Button
var _status: Label
var _net_label: Label
var _log: RichTextLabel
var _start: Button
var _force: Button
var _countdown: Label
var _changes_popup: AcceptDialog
var _tabs: TabContainer
var _tab_resets: Array = []
var _building := false


func _ready() -> void:
	lobby = Game.lobby
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	lobby.room_changed.connect(_refresh)
	lobby.message.connect(_on_message)
	if Game.net.has_signal("status"):
		Game.net.status.connect(_on_message)
	_refresh()


func _exit_tree() -> void:
	if lobby.room_changed.is_connected(_refresh):
		lobby.room_changed.disconnect(_refresh)
	if lobby.message.is_connected(_on_message):
		lobby.message.disconnect(_on_message)
	if Game.net.has_signal("status") and Game.net.status.is_connected(_on_message):
		Game.net.status.disconnect(_on_message)


func _on_message(t: String) -> void:
	if _log:
		_log.append_text("[color=#%s]%s[/color]  %s\n" % [UiStyle.DIM.to_html(false), Time.get_time_string_from_system().left(5), t])


# --------------------------------------------------------------------------- build
func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UiStyle.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var stripe := ColorRect.new()
	stripe.color = UiStyle.ACCENT
	stripe.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	stripe.offset_right = 6
	add_child(stripe)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for k in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(k, 40)
	for k in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k, 26)
	add_child(margin)
	var root := UiStyle.vbox(12)
	margin.add_child(root)

	# top bar
	var top := UiStyle.hbox(12)
	root.add_child(top)
	var title := UiStyle.heading("ROOM", 44)
	top.add_child(title)
	_net_label = UiStyle.label("", 17, UiStyle.DIM)
	_net_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_net_label)
	_invite = UiStyle.button("Copy invite code")
	_invite.tooltip_text = "Copies the code your friend types into JOIN GAME (it is just your address + port)"
	_invite.pressed.connect(func() -> void:
		var c: String = Game.net.invite_code()
		DisplayServer.clipboard_set(c)
		_on_message("Invite code copied: %s" % c))
	top.add_child(_invite)
	_counter = UiStyle.button("No changes")
	_counter.tooltip_text = "Settings that differ from the default sheet (click for the list)"
	_counter.pressed.connect(_show_changes)
	top.add_child(_counter)
	_reset_all = UiStyle.button("Reset all")
	_reset_all.pressed.connect(func() -> void: lobby.request("reset_all"))
	top.add_child(_reset_all)
	var leave := UiStyle.button("Leave room")
	leave.pressed.connect(func() -> void: Game.go_to_menu())
	top.add_child(leave)

	var cols := UiStyle.hbox(20)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# left: slots + people
	var lp := UiStyle.panel(UiStyle.ACCENT, 16)
	lp.custom_minimum_size = Vector2(560, 0)
	cols.add_child(lp)
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lp.add_child(lscroll)
	var lv := UiStyle.vbox(10)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(lv)
	lv.add_child(UiStyle.section("Slots  (drag a name onto a slot)"))
	_slots_box = UiStyle.vbox(8)
	lv.add_child(_slots_box)
	lv.add_child(UiStyle.section("Spectators"))
	_spec_box = UiStyle.vbox(6)
	_spec_box.set_drag_forwarding(Callable(), _can_drop.bind(-1), _drop.bind(-1))
	_spec_box.custom_minimum_size = Vector2(0, 34)
	lv.add_child(_spec_box)
	_me_box = UiStyle.hbox(8)
	lv.add_child(_me_box)
	_host_box = UiStyle.vbox(8)
	lv.add_child(_host_box)

	# right: settings tabs
	var rp := UiStyle.panel(Color(0, 0, 0, 0), 12)
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(rp)
	_tabs = TabContainer.new()
	rp.add_child(_tabs)
	for tab in SettingsSheet.TABS:
		_tabs.add_child(_build_tab(tab))

	# bottom: log + start
	var bot := UiStyle.hbox(16)
	root.add_child(bot)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.custom_minimum_size = Vector2(0, 90)
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot.add_child(_log)
	var sv := UiStyle.vbox(6)
	bot.add_child(sv)
	_countdown = UiStyle.label("", 30, UiStyle.ACCENT, UiStyle.font_head(true))
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(_countdown)
	var sr := UiStyle.hbox(8)
	sv.add_child(sr)
	_force = UiStyle.button("Force start")
	_force.tooltip_text = "Start without waiting for everyone to be ready"
	_force.pressed.connect(func() -> void: lobby.request("start", [true]))
	sr.add_child(_force)
	_start = UiStyle.button("START", true)
	_start.custom_minimum_size = Vector2(240, 56)
	_start.add_theme_font_size_override("font_size", 30)
	_start.pressed.connect(func() -> void:
		if lobby.room.get("state", "") == "countdown":
			lobby.request("cancel_start")
		else:
			lobby.request("start", [false]))
	sr.add_child(_start)
	_status = UiStyle.hint("", 14)
	sv.add_child(_status)

	_changes_popup = AcceptDialog.new()
	_changes_popup.title = "Changes from the default sheet"
	add_child(_changes_popup)


func _build_tab(tab: String) -> Control:
	var sc := ScrollContainer.new()
	sc.name = tab
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := UiStyle.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var entries: Array = lobby.sheet.tab_entries(tab)
	if entries.is_empty():
		v.add_child(UiStyle.hint("Nothing here yet. Add  @export var exp_<name> := false  to game_rules / hunter_stats / survivor_stats and it shows up as a toggle."))
	for e in entries:
		v.add_child(_build_row(e))
	var rt := UiStyle.button("Reset tab")
	rt.size_flags_horizontal = Control.SIZE_SHRINK_END
	rt.pressed.connect(func() -> void: lobby.request("reset_tab", [tab]))
	_tab_resets.append(rt)
	v.add_child(rt)
	return sc


func _build_row(e: Dictionary) -> Control:
	var id: String = e["id"]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 1, 3, Vector4(10, 4, 10, 4)))
	var h := UiStyle.hbox(10)
	panel.add_child(h)
	var name_l := UiStyle.label(e["label"], 17)
	name_l.custom_minimum_size = Vector2(260, 0)
	h.add_child(name_l)
	var ctl: Control
	var val := UiStyle.label("", 15, UiStyle.DIM)
	val.custom_minimum_size = Vector2(170, 0)
	match str(e["kind"]):
		"pct", "int", "secs":
			var box := UiStyle.hbox(6)
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var s := HSlider.new()
			s.min_value = int(e.get("min", 0))
			s.max_value = int(e.get("max", 100))
			s.step = 1
			s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			s.custom_minimum_size = Vector2(150, 0)
			s.focus_mode = Control.FOCUS_NONE
			# item 43: exact number box; same "set" request as the slider (counter / reset / broadcast).
			# SpinBox commits typed text on Enter or focus loss (update_on_text_changed stays off).
			var sp := SpinBox.new()
			sp.min_value = lobby.sheet.hard_min(id)
			sp.max_value = lobby.sheet.hard_max(id)
			sp.step = 1
			sp.custom_minimum_size = Vector2(96, 0)
			sp.suffix = "%" if e["kind"] == "pct" else ("s" if e["kind"] == "secs" else "")
			s.value_changed.connect(func(v: float) -> void:
				if not _building:
					sp.set_value_no_signal(v)
					lobby.request("set", [id, int(v)]))
			sp.value_changed.connect(func(v: float) -> void:
				if not _building:
					s.set_value_no_signal(v)
					lobby.request("set", [id, int(v)]))
			box.add_child(s)
			box.add_child(sp)
			_spins[id] = sp
			ctl = box
			_sliders[id] = s
		"choice":
			var o := OptionButton.new()
			o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			o.focus_mode = Control.FOCUS_NONE
			for opt in lobby.sheet.options_of(id):
				o.add_item(lobby.sheet.option_label(id, opt))
				o.set_item_metadata(o.item_count - 1, opt)
			o.item_selected.connect(func(i: int) -> void:
				if not _building:
					lobby.request("set", [id, o.get_item_metadata(i)]))
			ctl = o
		"bool":
			var c := CheckButton.new()
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.focus_mode = Control.FOCUS_NONE
			c.toggled.connect(func(on: bool) -> void:
				if not _building:
					lobby.request("set", [id, on]))
			ctl = c
		"seed":
			var sb := SpinBox.new()
			sb.min_value = 0
			sb.max_value = 2147483646
			sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sb.value_changed.connect(func(v: float) -> void:
				if not _building:
					lobby.request("set", [id, int(v)]))
			ctl = sb
	h.add_child(ctl)
	h.add_child(val)
	var rb := UiStyle.button("↺")
	rb.tooltip_text = "Reset to default"
	rb.custom_minimum_size = Vector2(40, 0)
	rb.pressed.connect(func() -> void: lobby.request("reset", [id]))
	h.add_child(rb)
	_rows[id] = {"panel": panel, "ctl": ctl, "val": val, "reset": rb}
	return panel


# --------------------------------------------------------------------------- refresh
func _refresh() -> void:
	if not lobby.is_open():
		_net_label.text = Game.net.room_label()
		_invite.visible = false
		return
	var room: Dictionary = lobby.room
	var host: bool = lobby.is_host()
	var sheet: RefCounted = lobby.sheet
	sheet.values = room.get("settings", sheet.values)
	_building = true
	for id in _rows:
		var r: Dictionary = _rows[id]
		var v: Variant = sheet.get_value(id)
		var ctl: Control = r["ctl"]
		if _sliders.has(id):
			var sl := _sliders[id] as HSlider
			var sp := _spins[id] as SpinBox
			sl.set_value_no_signal(float(v))
			sl.editable = host
			if not sp.get_line_edit().has_focus():  # never overwrite what the host is typing
				sp.set_value_no_signal(float(v))
			sp.editable = host
			ctl = sl  # the generic slider branch below finishes it
		if ctl is HSlider:
			(ctl as HSlider).set_value_no_signal(float(v))
		elif ctl is OptionButton:
			var o := ctl as OptionButton
			for i in o.item_count:
				if str(o.get_item_metadata(i)) == str(v):
					o.select(i)
		elif ctl is CheckButton:
			(ctl as CheckButton).set_pressed_no_signal(bool(v))
		elif ctl is SpinBox:
			(ctl as SpinBox).set_value_no_signal(float(v))
		ctl.set("disabled", not host)
		if ctl is HSlider:
			(ctl as HSlider).editable = host
		elif ctl is SpinBox:
			(ctl as SpinBox).editable = host
		(r["val"] as Label).text = sheet.value_text(id)
		var changed: bool = sheet.is_changed(id)
		(r["panel"] as PanelContainer).add_theme_stylebox_override("panel", UiStyle.box(
			Color(UiStyle.ACCENT, 0.16) if changed else Color(0, 0, 0, 0),
			UiStyle.ACCENT if changed else Color(0, 0, 0, 0), 1, 3, Vector4(10, 4, 10, 4)))
		(r["val"] as Label).add_theme_color_override("font_color", UiStyle.ACCENT.lightened(0.2) if changed else UiStyle.DIM)
		(r["reset"] as Button).visible = host
		(r["reset"] as Button).disabled = not changed
	_building = false
	var n: int = sheet.changes().size()
	_counter.text = counter_text()
	_counter.add_theme_color_override("font_color", UiStyle.ACCENT if n > 0 else UiStyle.DIM)
	_reset_all.visible = host
	_reset_all.disabled = n == 0
	for b in _tab_resets:
		(b as Button).visible = host
	# tab titles carry their own change count
	for i in SettingsSheet.TABS.size():
		var tab: String = SettingsSheet.TABS[i]
		var tn := 0
		for e in sheet.tab_entries(tab):
			if sheet.is_changed(e["id"]):
				tn += 1
		_tabs.set_tab_title(i, tab if tn == 0 else "%s (%d)" % [tab, tn])
	_net_label.text = Game.net.room_label()
	_invite.visible = Game.net.online and Game.net.is_server()
	_rebuild_people()
	var st := str(room.get("state", "room"))
	_countdown.text = "Starting in %d..." % ceili(float(room.get("countdown", 0.0))) if st == "countdown" else ("Match in progress" if st == "match" else "")
	_start.visible = host
	_force.visible = host
	_start.text = "CANCEL" if st == "countdown" else "START"
	var nr: Array = lobby.not_ready()
	_status.text = "" if nr.is_empty() else "Not ready: " + ", ".join(nr.map(func(p: int) -> String: return lobby.player_name(p)))


func counter_text() -> String:
	var n: int = lobby.sheet.changes().size()
	return "No changes" if n == 0 else ("1 change" if n == 1 else "%d changes" % n)


func is_row_highlighted(id: String) -> bool:
	var sb := (_rows[id]["panel"] as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
	return sb != null and sb.bg_color.a > 0.01


func _show_changes() -> void:
	var lines: PackedStringArray = lobby.sheet.change_lines()
	_changes_popup.dialog_text = "Everything is at the default." if lines.is_empty() else "\n".join(lines)
	_changes_popup.popup_centered()


var _open_menus: int = 0
var _spins := {}    # setting id -> SpinBox beside its slider (item 43)
var _sliders := {}  # setting id -> HSlider
var _rebuild_pending: bool = false


func _rebuild_people() -> void:
	# A dropdown is open: rebuilding now would free it and close the menu
	# (the host's ping refresh re-broadcasts the room every second). Wait for it to close.
	if _open_menus > 0:
		_rebuild_pending = true
		return
	_rebuild_pending = false
	for box in [_slots_box, _spec_box, _me_box, _host_box]:
		for c in box.get_children():
			c.queue_free()
	var room: Dictionary = lobby.room
	var host: bool = lobby.is_host()
	var me: int = lobby.my_id()
	var slots: Array = room.get("slots", [])
	for i in slots.size():
		_slots_box.add_child(_slot_card(i, slots[i], host, me))
	if slots.is_empty():
		_slots_box.add_child(UiStyle.hint("No slots yet - the host adds them (Add slot). Starting with none = free camera." if not host else "No slots yet. Add slot for every survivor / monster you want (human or AI)."))
	if host:
		var add := UiStyle.button("+  Add slot", true)
		add.tooltip_text = "One more slot (set it to Survivor / Monster, Human or AI, or Spectator)"
		add.pressed.connect(func() -> void: lobby.request("add_slot", ["survivor", "empty"]))
		_slots_box.add_child(add)
	for p in lobby.spectators():
		_spec_box.add_child(_person_row(int(p), host, me))
	if lobby.spectators().is_empty():
		_spec_box.add_child(UiStyle.hint("(nobody)"))
	# requests
	var reqs: Dictionary = room.get("requests", {})
	if host and not reqs.is_empty():
		_host_box.add_child(UiStyle.section("Slot requests"))
		for p in reqs:
			var r := UiStyle.hbox(8)
			var team: String = slots[int(reqs[p])]["team"] if int(reqs[p]) < slots.size() else "?"
			var l := UiStyle.label("%s wants %s" % [lobby.player_name(int(p)), team], 16)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.add_child(l)
			var ok := UiStyle.button("Approve", true)
			ok.pressed.connect(func() -> void: lobby.request("approve", [int(p)]))
			r.add_child(ok)
			var no := UiStyle.button("Deny")
			no.pressed.connect(func() -> void: lobby.request("deny", [int(p)]))
			r.add_child(no)
			_host_box.add_child(r)
	# my own controls
	var my_slot: int = lobby.slot_of(me)
	if my_slot >= 0 and not host:
		var rd := CheckButton.new()
		rd.text = "Ready"
		rd.focus_mode = Control.FOCUS_NONE
		rd.button_pressed = bool(room["players"].get(me, {}).get("ready", false))
		rd.toggled.connect(func(on: bool) -> void: lobby.request("ready", [on]))
		_me_box.add_child(rd)
	if my_slot >= 0:
		var sp := UiStyle.button("Spectate")
		sp.pressed.connect(func() -> void: lobby.request("request_slot", [-1]))
		_me_box.add_child(sp)
	# host tools
	if host:
		_host_box.add_child(UiStyle.section("Host"))
		var r1 := UiStyle.hbox(8)
		var sw := UiStyle.button("Swap sides")
		sw.pressed.connect(func() -> void: lobby.request("swap"))
		r1.add_child(sw)
		var rn := UiStyle.button("Randomize sides")
		rn.pressed.connect(func() -> void: lobby.request("randomize"))
		r1.add_child(rn)
		_host_box.add_child(r1)
		var r2 := UiStyle.hbox(16)
		var lk := CheckButton.new()
		lk.text = "Lock room"
		lk.focus_mode = Control.FOCUS_NONE
		lk.button_pressed = bool(room.get("locked", false))
		lk.toggled.connect(func(on: bool) -> void: lobby.request("lock", [on]))
		r2.add_child(lk)
		var fp := CheckButton.new()
		fp.text = "Free slot picking (no approval)"
		fp.focus_mode = Control.FOCUS_NONE
		fp.button_pressed = bool(room.get("free_pick", false))
		fp.toggled.connect(func(on: bool) -> void: lobby.request("free_pick", [on]))
		r2.add_child(fp)
		_host_box.add_child(r2)


func _slot_card(i: int, s: Dictionary, host: bool, me: int) -> Control:
	var team: String = s["team"]
	var col: Color = UiStyle.SURVIVOR if team == "survivor" else (UiStyle.MONSTER if team == "monster" else UiStyle.DIM)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiStyle.box(Color(col, 0.10), col, 2, 4, Vector4(12, 8, 12, 8)))
	p.set_drag_forwarding(Callable(), _can_drop.bind(i), _drop.bind(i))
	var h := UiStyle.hbox(10)
	p.add_child(h)
	var tl := UiStyle.label(team.to_upper(), 22, col.lightened(0.25), UiStyle.font_head(true))
	tl.custom_minimum_size = Vector2(120, 0)
	h.add_child(tl)
	var who := ""
	match str(s["kind"]):
		"human":
			var pid := int(s["peer"])
			who = lobby.player_name(pid) + ("  (you)" if pid == me else "")
			if pid == int(lobby.room["host"]):
				who += "  [host]"
			elif bool(lobby.room["players"].get(pid, {}).get("ready", false)):
				who += "  READY"
			who += _link_text(pid)
		"ai":
			who = "AI"
		_:
			who = "Open - waiting for a player"
	var wl := _name_button(who, int(s["peer"]) if s["kind"] == "human" else 0, host)
	wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(wl)
	if host:
		var o := OptionButton.new()
		o.focus_mode = Control.FOCUS_NONE
		var opts: Array = lobby.slot_choices()  # [label, team, kind]
		for k in opts.size():
			o.add_item(opts[k][0])
			var kind: String = "human" if s["kind"] in ["human", "empty"] else "ai"
			if opts[k][1] == team and opts[k][2] == kind:
				o.select(k)
		# keep the room from rebuilding (and closing this menu) while it is open
		o.get_popup().about_to_popup.connect(func() -> void: _open_menus += 1)
		o.get_popup().popup_hide.connect(func() -> void:
			_open_menus = maxi(0, _open_menus - 1)
			if _rebuild_pending and is_inside_tree():
				_rebuild_people.call_deferred())
		o.item_selected.connect(func(k: int) -> void:
			lobby.request("slot_set", [i, opts[k][1], opts[k][2]]))
		h.add_child(o)
		var rm := UiStyle.button("Remove")
		rm.tooltip_text = "Remove this slot"
		rm.pressed.connect(func() -> void: lobby.request("remove_slot", [i]))
		h.add_child(rm)
		if lobby.slot_of(me) != i:
			var take := UiStyle.button("Take")
			take.tooltip_text = "Put yourself in this slot"
			take.pressed.connect(func() -> void: lobby.request("move", [me, i]))
			h.add_child(take)
	elif s["kind"] != "human" or int(s["peer"]) != me:
		var rq := UiStyle.button("Join" if bool(lobby.room.get("free_pick", false)) else "Request")
		rq.disabled = s["kind"] == "human"
		rq.pressed.connect(func() -> void: lobby.request("request_slot", [i]))
		h.add_child(rq)
	return p


## "   Direct · 38 ms" / "   Relayed · 95 ms" for a remote player (online rooms only).
func _link_text(pid: int) -> String:
	var pl: Dictionary = lobby.room["players"].get(pid, {})
	var ping := int(pl.get("ping", 0))
	var link := str(pl.get("link", ""))
	var parts: Array = []
	if link != "":
		parts.append(link)
	if ping > 0:
		parts.append("%d ms" % ping)
	return ("   " + " · ".join(parts)) if not parts.is_empty() else ""


func _person_row(pid: int, host: bool, me: int) -> Control:
	var h := UiStyle.hbox(8)
	var label: String = lobby.player_name(pid) + ("  (you)" if pid == me else "") + ("  [host]" if pid == int(lobby.room["host"]) else "")
	label += _link_text(pid)
	var b := _name_button(label, pid, host)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(b)
	if host:
		var slots: Array = lobby.room.get("slots", [])
		for i in slots.size():
			var mv := UiStyle.button("→ " + str(slots[i]["team"]).capitalize())
			mv.pressed.connect(func() -> void: lobby.request("move", [pid, i]))
			h.add_child(mv)
		if pid != me:
			var mh := UiStyle.button("Make host")
			mh.pressed.connect(func() -> void: lobby.request("transfer_host", [pid]))
			h.add_child(mh)
			if pid != 1:
				var k := UiStyle.button("Kick")
				k.add_theme_color_override("font_color", UiStyle.MONSTER.lightened(0.2))
				k.pressed.connect(func() -> void: lobby.request("kick", [pid]))
				h.add_child(k)
	return h


## A player's name: the host can drag it onto a slot (or the spectator list).
func _name_button(text: String, pid: int, host: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	if host and pid > 0:
		b.tooltip_text = "Drag onto a slot or the spectator list"
		b.set_drag_forwarding(func(_at: Vector2) -> Variant:
			var pv := UiStyle.label(text, 18, UiStyle.ACCENT)
			set_drag_preview(pv)
			return {"aih_peer": pid}, Callable(), Callable())
	return b


func _can_drop(_at: Vector2, data: Variant, _slot: int) -> bool:
	return lobby.is_host() and data is Dictionary and (data as Dictionary).has("aih_peer")


func _drop(_at: Vector2, data: Variant, slot: int) -> void:
	lobby.request("move", [int(data["aih_peer"]), slot])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			Game.go_to_menu()
		elif (event.physical_keycode == KEY_ENTER or event.physical_keycode == KEY_KP_ENTER) and lobby.is_host():
			lobby.request("start", [false])
