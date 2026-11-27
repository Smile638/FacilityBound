extends Node
## Central game-event bus (item 40). Child "Events" of the Game autoload (Game.events).
## World / props report match events here instead of calling the HUD / network directly:
##   announce {text}  power {}  keycard {}  panel {n}  door {what}  end {result, info}
## The HUD-side handling stays where it was; the network layer (Net) listens on the host and
## forwards the events to clients as reliable one-off messages (clients play sounds / show text).

signal event(kind: String, data: Dictionary)


func emit_event(kind: String, data: Dictionary = {}) -> void:
	event.emit(kind, data)
