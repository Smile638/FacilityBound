class_name Reflection
extends RefCounted
## Post-game reflection (rule-based templates, no language model). After every run each AI side
## reads the run timeline (World.timeline: zones entered for objectives, sightings, sounds, scent,
## dashes, stuns, lost trails, the catch / escape) plus its tactic usage and decision log, assigns
## credit or blame, and writes a first-person plain-language review:
##   what happened -> what went right / wrong -> how / why -> what I'll change next time.
## The "change" is not just words: it comes with bounded lessons that LearningMemory applies
## before the next run (tactic weight nudges of at most LearningConfig.reflection_step, plus
## location heat), so the next run actually plays differently.


static func _pct(x: float) -> String:
	return "%d%%" % roundi(x * 100.0)


static func _top(usage: Dictionary) -> Array:
	var total := 0.0
	for k in usage:
		total += float(usage[k])
	var arr: Array = []
	for k in usage:
		arr.append([float(usage[k]) / maxf(total, 0.001), k])
	arr.sort_custom(func(a, b): return a[0] > b[0])
	return arr


static func _events(timeline: Array, side: String, kind: String = "") -> Array:
	return timeline.filter(func(e): return e["side"] == side and (kind == "" or e["kind"] == kind))


static func _last(timeline: Array, side: String, kind: String) -> Dictionary:
	var ev := _events(timeline, side, kind)
	return ev[ev.size() - 1] if not ev.is_empty() else {}


const HUNTER_WORDS := {
	"chase": "chasing on sight", "flank": "flanking", "intercept": "cutting it off at its next objective",
	"track_scent": "following its scent", "investigate": "checking out sounds", "guard": "guarding objectives",
	"patrol_heat": "patrolling the usual hotspots", "reboard": "re-boarding smashed doors",
}
const SURVIVOR_WORDS := {
	"sneak": "sneaking crouched", "sprint": "sprinting", "hide": "hiding in cover", "dark": "keeping my light off",
	"smash": "smashing doors", "stash": "using stash rooms", "avoid_danger": "avoiding known danger spots",
	"rush": "walking openly",
}
const GOAL_WORDS := {
	"breaker": "the breaker", "keycard": "the keycard", "hack": "a hack panel", "exit": "the exit",
	"search": "search for hidden objectives", "flee": "get away", "hide": "hide", "wander": "look around",
}


## Hunter reflection. info: {result, duration, exit, usage, decisions, catch_zone}.
static func hunter(timeline: Array, info: Dictionary, step: float) -> Dictionary:
	var result: String = info["result"]
	var usage: Dictionary = info.get("usage", {})
	var top := _top(usage)
	var main: String = top[0][1] if not top.is_empty() else "patrol_heat"
	var main_share: float = top[0][0] if not top.is_empty() else 0.0
	var sighted := _events(timeline, "hunter", "sighted")
	var lost := _events(timeline, "hunter", "lost_sight")
	var stunned := _events(timeline, "hunter", "dash_stunned")
	var missed := _events(timeline, "hunter", "dash_missed")
	var dashes := _events(timeline, "hunter", "dash")
	var smelled := _events(timeline, "hunter", "smelled")
	var heard := _events(timeline, "hunter", "heard")
	var hacks := _events(timeline, "survivor", "objective").filter(func(e): return str(e["text"]).contains("hack"))
	var lessons := {}
	var heat: Array = []
	var parts: Array[String] = []
	var change := ""
	var dur: float = info.get("duration", 0.0)
	if result == "hunter":
		parts.append("I caught the survivor in the %s after %d seconds." % [info.get("catch_zone", "open"), int(dur)])
		if not sighted.is_empty():
			var first: Dictionary = sighted[0]
			parts.append("I first spotted them at %ds in the %s" % [int(first["t"]), first["zone"]] +
				(", and the dash closed the gap." if not dashes.is_empty() and missed.is_empty() and stunned.is_empty() else "."))
		parts.append("Most of my time went into %s (%s), and that paid off." % [HUNTER_WORDS.get(main, main), _pct(main_share)])
		lessons[main] = step
		change = "Next time I'll keep %s and check the %s early." % [HUNTER_WORDS.get(main, main), info.get("catch_zone", "same area")]
		heat.append({"key": "catch_heat", "pos": info.get("catch_pos", Vector3.ZERO), "amount": 2.0})
	else:
		if result == "survivor":
			parts.append("The survivor got out through the %s exit after %d seconds." % [info.get("exit", "?"), int(dur)])
		else:
			parts.append("Time ran out after %d seconds and I never caught the survivor." % int(dur))
		var why := ""
		var alt := "intercept"
		if sighted.is_empty():
			why = "I never saw them once; I spent %s of the run %s, which was the wrong place to be." % [_pct(main_share), HUNTER_WORDS.get(main, main)]
			alt = "investigate" if heard.size() >= 2 else ("track_scent" if not smelled.is_empty() else "guard")
			if not hacks.is_empty():
				why += " I heard them hacking in the %s and didn't get there in time." % hacks[0]["zone"]
				alt = "guard"
		elif not stunned.is_empty():
			var st: Dictionary = stunned[0]
			why = "I had them, but my dash in the %s went into a wall and stunned me - that's where they got away." % st["zone"]
			alt = "flank"
		elif not missed.is_empty():
			why = "I dashed at them in the %s but they stepped out of the line during my wind-up." % missed[0]["zone"]
			alt = "flank"
		elif not lost.is_empty():
			var l: Dictionary = lost[lost.size() - 1]
			why = "I saw them %d time(s) but lost sight in the %s at %ds and never picked the trail back up." % [sighted.size(), l["zone"], int(l["t"])]
			alt = "track_scent" if smelled.is_empty() else "intercept"
		else:
			why = "I relied on %s (%s) and it didn't work." % [HUNTER_WORDS.get(main, main), _pct(main_share)]
		if alt == main:
			alt = "intercept" if main != "intercept" else "investigate"
		parts.append(why)
		lessons[main] = -step
		lessons[alt] = step
		change = "Next time I'll do less %s and more %s." % [HUNTER_WORDS.get(main, main), HUNTER_WORDS.get(alt, alt)]
		if result == "survivor" and info.has("exit_pos"):
			heat.append({"key": "objective_heat", "pos": info["exit_pos"], "amount": 2.0})
		var lp: Dictionary = _last(timeline, "hunter", "lost_sight")
		if not lp.is_empty():
			heat.append({"key": "survivor_heat", "pos": lp["pos"], "amount": 2.0})
	if not dashes.is_empty():
		var caught_d := _events(timeline, "hunter", "dash_caught").size()
		parts.append("I dashed %d time(s): %d caught them, %d hit a wall, %d missed - my learned dash odds are near %.0f%% / mid %.0f%% / far %.0f%%." % [
			dashes.size(), caught_d, stunned.size(), missed.size(),
			LearningMemory.dash_success_estimate("near") * 100.0, LearningMemory.dash_success_estimate("mid") * 100.0, LearningMemory.dash_success_estimate("far") * 100.0])
	parts.append(change)
	return {"side": "hunter", "result": result, "text": " ".join(parts), "lessons": lessons, "heat": heat}


## Survivor reflection.
static func survivor(timeline: Array, info: Dictionary, step: float) -> Dictionary:
	var result: String = info["result"]
	var usage: Dictionary = info.get("usage", {})
	var top := _top(usage)
	var main: String = top[0][1] if not top.is_empty() else "sneak"
	var main_share: float = top[0][0] if not top.is_empty() else 0.0
	var goals := _events(timeline, "survivor", "goal")
	var spotted := _events(timeline, "survivor", "spotted_hunter")
	var objectives := _events(timeline, "survivor", "objective")
	var dur: float = info.get("duration", 0.0)
	var lessons := {}
	var heat: Array = []
	var parts: Array[String] = []
	var share := func(k: String) -> float:
		var t := 0.0
		for x in usage:
			t += float(usage[x])
		return float(usage.get(k, 0.0)) / maxf(t, 0.001)
	if result == "hunter":
		var zone: String = info.get("catch_zone", "open")
		var last_goal: Dictionary = {}
		for g in goals:
			if float(g["t"]) <= dur:
				last_goal = g
		if not last_goal.is_empty() and last_goal.get("goal", "") in ["breaker", "keycard", "hack", "exit"]:
			parts.append("I went into the %s to get %s, but it probably wasn't a great idea - the hunter caught me there %d seconds later." % [
				last_goal["zone"], GOAL_WORDS.get(last_goal["goal"], last_goal["goal"]), maxi(0, int(dur - float(last_goal["t"])))])
		else:
			parts.append("The hunter caught me in the %s after %d seconds." % [zone, int(dur)])
		if not spotted.is_empty():
			var sp: Dictionary = spotted[spotted.size() - 1]
			parts.append("I saw it coming in the %s at %ds and still couldn't shake it." % [sp["zone"], int(sp["t"])])
		else:
			parts.append("I never even saw it coming.")
		var change := ""
		if share.call("sprint") > 0.25:
			parts.append("I was sprinting %s of the time, and the noise probably gave me away." % _pct(share.call("sprint")))
			lessons["sprint"] = -step
			lessons["sneak"] = step
			change = "Next time I'll sneak more and only sprint when it's actually chasing me."
		elif share.call("dark") < 0.4:
			parts.append("My flashlight was on most of the run, so it could see me from far away.")
			lessons["dark"] = step
			lessons["rush"] = -step
			change = "Next time I'll keep the light off more."
		elif main == "hide":
			parts.append("I spent %s of the run hiding and it found me anyway." % _pct(main_share))
			lessons["hide"] = -step
			lessons["avoid_danger"] = step
			change = "Next time I'll keep moving and stay away from the %s." % zone
		else:
			lessons[main] = -step
			lessons["avoid_danger"] = step
			change = "Next time I'll do less %s and avoid the %s." % [SURVIVOR_WORDS.get(main, main), zone]
		parts.append(change)
		heat.append({"key": "sighting_heat", "pos": info.get("catch_pos", Vector3.ZERO), "amount": 2.0})
	else:
		if result == "survivor":
			parts.append("I escaped through the %s exit after %d seconds." % [info.get("exit", "?"), int(dur)])
		else:
			parts.append("I ran out of time after %d seconds - I wasn't caught, but I didn't get out either." % int(dur))
		if not objectives.is_empty():
			var o: Dictionary = objectives[0]
			parts.append("Getting %s early in the %s set me up." % [str(o["text"]).trim_prefix("got "), o["zone"]])
		if not spotted.is_empty():
			parts.append("The hunter spotted me %d time(s) but %s kept me alive." % [spotted.size(), SURVIVOR_WORDS.get(main, main)])
		if result == "survivor":
			lessons[main] = step
			parts.append("Next time I'll keep %s (%s of the run) - it worked." % [SURVIVOR_WORDS.get(main, main), _pct(main_share)])
		else:
			lessons["rush"] = step
			lessons[main] = -step * 0.5
			parts.append("Next time I'll be bolder and move faster between objectives instead of so much %s." % SURVIVOR_WORDS.get(main, main))
	return {"side": "survivor", "result": result, "text": " ".join(parts), "lessons": lessons, "heat": heat}
