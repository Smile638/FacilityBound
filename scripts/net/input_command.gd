extends RefCounted
## One input command (item 40): the single interface every controller drives a character through.
##   keyboard / mouse -> from_keyboard()      AI brains write the same fields on the actor directly
##   network          -> from_dict() of what the client sent (host applies it to the remote player)
## apply_to() is the only place a command turns into actor intent, so a remote human, a local human
## and (through the same fields) the AI all move the characters the same way.

var seq := 0
var move := Vector3.ZERO      # world-space move intent (camera-relative already resolved), |move| <= 1
var look := Vector3.FORWARD   # flat forward the player is looking (hearing quadrants, survivor torch, monster body)
var forward := false          # W held (survivor speed meter)
var sprint := false
var crouch := false
var interact := false
var dash := 0                 # dash press counter (edge-triggered: a higher number = one more press)
var attack := 0
var heavy := 0
var flashlight := true        # resulting torch state


static func from_keyboard(actor: Node) -> RefCounted:
	var c = load("res://scripts/net/input_command.gd").new()
	var rig: CameraRig = actor.world.camera_rig
	c.move = rig.move_vector(Input.get_vector("move_left", "move_right", "move_up", "move_down"))
	c.look = rig.forward_flat()
	c.forward = Input.is_action_pressed("move_up")
	c.sprint = Input.is_action_pressed("sprint")
	c.crouch = Input.is_action_pressed("crouch")
	c.interact = Input.is_action_pressed("interact")
	c.dash = int(actor.cmd_dash_seen)
	# NOTE: not `int(x or 0)`: GDScript's `or` returns a bool, so that read every counter >= 1 as 1
	# and from the third press on (counter 2) "1 + 1" never beat it again - the attack locked out.
	var seen_a: Variant = actor.get("cmd_attack_seen")
	var seen_h: Variant = actor.get("cmd_heavy_seen")
	c.attack = int(seen_a) if seen_a != null else 0
	c.heavy = int(seen_h) if seen_h != null else 0
	if actor is Hunter:
		if Input.is_action_just_pressed("monster_dash"):
			c.dash += 1
		if Input.is_action_just_pressed("monster_attack"):
			c.attack += 1
		if Input.is_action_just_pressed("monster_attack_heavy"):
			c.heavy += 1
	if actor is Survivor:
		c.flashlight = actor.flashlight_on
		if Input.is_action_just_pressed("flashlight"):
			c.flashlight = not c.flashlight
	return c


func to_dict() -> Dictionary:
	return {"q": seq, "m": move, "l": look, "f": forward, "s": sprint, "c": crouch, "i": interact, "d": dash, "t": flashlight, "a": attack, "h": heavy}


static func from_dict(d: Dictionary) -> RefCounted:
	var c = load("res://scripts/net/input_command.gd").new()
	c.seq = int(d.get("q", 0))
	var m: Variant = d.get("m", Vector3.ZERO)
	c.move = (m as Vector3).limit_length(1.0) if m is Vector3 else Vector3.ZERO
	var l: Variant = d.get("l", Vector3.FORWARD)
	c.look = l if l is Vector3 and (l as Vector3).length() > 0.01 else Vector3.FORWARD
	c.forward = bool(d.get("f", false))
	c.sprint = bool(d.get("s", false))
	c.crouch = bool(d.get("c", false))
	c.interact = bool(d.get("i", false))
	c.dash = int(d.get("d", 0))
	c.attack = int(d.get("a", 0))
	c.heavy = int(d.get("h", 0))
	c.flashlight = bool(d.get("t", true))
	return c


func apply_to(actor: Node) -> void:
	var look_flat := Vector3(look.x, 0.0, look.z)
	if look_flat.length() > 0.01:
		look_flat = look_flat.normalized()
	if actor is Hunter:
		var h: Hunter = actor
		h.move_input = move
		h.want_sprint = sprint
		h.throttle = 1.0
		h.want_interact = interact
		if look_flat.length() > 0.01:
			h.look_heading = look_flat
		if dash > h.cmd_dash_seen:
			h.cmd_dash_seen = dash
			h.request_dash()
		if attack > h.cmd_attack_seen:
			h.cmd_attack_seen = attack
			h.request_attack(false)
		if heavy > h.cmd_heavy_seen:
			h.cmd_heavy_seen = heavy
			h.request_attack(true)
	elif actor is Survivor:
		var s: Survivor = actor
		s.move_input = move
		s.want_run = sprint
		s.want_crouch = crouch
		if look_flat.length() > 0.01:
			s.aim_dir = look_flat
		s.flashlight_on = flashlight
		s.want_interact = interact
		s.cmd_forward = forward
		s.cmd_dash_seen = dash
	if not actor.interacting:
		actor.interact_choice = actor.nearest_interactable()
