class_name WinRateWidget
extends Control
## scenes/ui/win_rate_widget.tscn - glanceable hunter vs survivor win rate, read from
## LearningMemory.winrate() (a counter separate from learning; console `winrate reset` clears it).
## Big HUNTER % / SURVIVOR %, run + timeout count, a red/blue split bar and a "last N runs" pip
## strip with its own win %. Redraws itself every refresh_interval seconds (live during training).

@export var compact := false
@export var hunter_color := Color(0.9, 0.26, 0.2)
@export var survivor_color := Color(0.3, 0.66, 0.95)
@export var timeout_color := Color(0.55, 0.55, 0.55)
@export var background := Color(0.02, 0.025, 0.03, 0.7)
@export var big_font_size := 40
@export var small_font_size := 15
@export var refresh_interval := 0.5

var _acc := 0.0
var _w: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(300, 92) if compact else Vector2(560, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh()


func refresh() -> void:
	_w = LearningMemory.winrate()
	queue_redraw()


func _process(delta: float) -> void:
	_acc += delta
	if _acc >= refresh_interval and is_visible_in_tree():
		_acc = 0.0
		refresh()


func _draw() -> void:
	if _w.is_empty():
		return
	var f := get_theme_default_font()
	var fb: Font = UiStyle.font_head(true)  # condensed caps for the big numbers (UI overhaul)
	var sz := size
	var big := int(big_font_size * (0.6 if compact else 1.0))
	var small := int(small_font_size * (0.85 if compact else 1.0))
	draw_rect(Rect2(Vector2.ZERO, sz), background)
	var pad := 8.0
	var y := pad + big
	var total: int = _w["total"]
	draw_string(fb, Vector2(pad, y), "MONSTER %.0f%%" % _w["hunter_pct"], HORIZONTAL_ALIGNMENT_LEFT, -1, big, hunter_color)
	draw_string(fb, Vector2(pad, y), "SURVIVOR %.0f%%" % _w["survivor_pct"], HORIZONTAL_ALIGNMENT_RIGHT, sz.x - pad * 2.0, big, survivor_color)
	y += small + 4.0
	var info := "%d runs  ·  monster %d  ·  survivor %d  ·  time-ups %d" % [total, _w["hunter"], _w["survivor"], _w["timeout"]]
	if not compact:
		info += "  ·  since %s" % str(_w["since"]).get_slice(" (", 0).replace("T", " ")
	draw_string(f, Vector2(pad, y), info, HORIZONTAL_ALIGNMENT_LEFT, sz.x - pad * 2.0, small, Color(0.9, 0.9, 0.9))
	y += 6.0
	# split bar
	var bar := Rect2(pad, y, sz.x - pad * 2.0, 12.0 if compact else 18.0)
	draw_rect(bar, Color(0.15, 0.15, 0.15))
	if total > 0:
		var hw: float = bar.size.x * _w["hunter"] / total
		var tw: float = bar.size.x * _w["timeout"] / total
		draw_rect(Rect2(bar.position, Vector2(hw, bar.size.y)), hunter_color)
		draw_rect(Rect2(bar.position + Vector2(hw, 0), Vector2(tw, bar.size.y)), timeout_color)
		draw_rect(Rect2(bar.position + Vector2(hw + tw, 0), Vector2(bar.size.x - hw - tw, bar.size.y)), survivor_color)
	else:  # fresh counter: neutral 50 / 50
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * 0.5, bar.size.y)), hunter_color.darkened(0.4))
		draw_rect(Rect2(bar.position + Vector2(bar.size.x * 0.5, 0), Vector2(bar.size.x * 0.5, bar.size.y)), survivor_color.darkened(0.4))
	draw_line(Vector2(bar.position.x + bar.size.x * 0.5, bar.position.y - 2), Vector2(bar.position.x + bar.size.x * 0.5, bar.end.y + 2), Color.WHITE, 1.0)
	y = bar.end.y + 6.0
	# last-N pips
	var rec: Array = _w["recent"]
	var n: int = LearningMemory.config.winrate_recent_runs
	var pip := minf(14.0 if not compact else 10.0, (sz.x * 0.55) / maxf(n, 1) - 2.0)
	draw_string(f, Vector2(pad, y + pip), "last %d:" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(0.85, 0.85, 0.85))
	var x0 := pad + (52.0 if compact else 64.0)
	for i in range(n):
		var r := Rect2(x0 + i * (pip + 2.0), y + 2.0, pip, pip)
		if i < rec.size():
			var c: Color = {"h": hunter_color, "s": survivor_color}.get(rec[i], timeout_color)
			draw_rect(r, c)
		else:
			draw_rect(r, Color(0.3, 0.3, 0.3), false, 1.0)
	var lx := x0 + n * (pip + 2.0) + 6.0
	draw_string(f, Vector2(lx, y + pip), "M %.0f%%  ·  S %.0f%%" % [_w["recent_hunter_pct"], _w["recent_survivor_pct"]], HORIZONTAL_ALIGNMENT_LEFT, sz.x - lx - pad, small, Color.WHITE)
