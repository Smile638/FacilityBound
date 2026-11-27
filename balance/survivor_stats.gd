class_name SurvivorStats
extends Resource
## All survivor balance values (metres, seconds). Edit res://balance/survivor_stats.tres in the inspector.

@export_category("Survivor")
@export_group("Health")
## Starting / maximum hit points. The monster must land attacks to deal damage; 0 HP is a catch.
@export var max_health := 100.0
@export_group("Movement")
@export var walk_speed := 3.2
@export var walk_speed_max := 4.5
@export var run_speed := 8.3
@export var run_speed_max := 12.45
@export var crouch_speed := 2.9
## Speed meter (separate from the monster's momentum): while forward (W, or the AI's forward-move
## intent) is held, walk climbs from walk_speed to walk_speed_max and run from run_speed to
## run_speed_max, sharing one ramp (defaults: 3.2 -> 4.5 walk and 8.3 -> 12.45 run).
## Rate = 1 / ramp_time, used both for the climb and for the decay back to the start once forward
## is released (the survivor itself stops instantly, no carry-over; pressing W again resumes from
## the current meter). Turning never reduces it. Crouch unaffected.
@export var survivor_speed_ramp_time := 6.0
@export var body_turn_speed := 14.0
## Capsule heights; the crouched one fits under low covers.
@export var stand_height := 1.8
@export var crouch_height := 0.8

@export_group("Noise")
@export var step_distance := 2.9
@export var walk_noise_radius := 10.6
@export var run_noise_radius := 23.75
## 0 = crouching is silent.
@export var crouch_noise_radius := 0.0

@export_group("Senses")
@export var eye_height := 1.5
@export var dark_vision_range := 4.5
@export var dark_vision_range_powered := 12.0
@export var flashlight_range := 24.0
@export var flashlight_range_powered := 27.5
@export var flashlight_half_angle_deg := 31.0
## Hidden objectives are noticed when seen within this distance.
@export var discover_range := 6.9
@export var discover_range_powered := 10.6
@export var hearing_multiplier := 1.0
@export var wall_muffle := 0.55

@export_group("Scent Trail")
@export var scent_interval_moving := 0.4
@export var scent_interval_still := 2.67

@export_group("Lights (player view)")
@export var flashlight_energy := 6.0
@export var flashlight_color := Color(1.0, 0.95, 0.8)
@export var dark_vision_energy := 0.6
@export var dark_vision_color := Color(0.6, 0.65, 0.8)

@export_group("Hiding Limit (low covers)")
## Seconds a survivor can stay concealed under one low cover in a row. After that the cover stops
## hiding them (normal hunter sight applies) until they leave it.
@export var hide_max_duration := 8.0
## After leaving a cover (or overstaying), no cover conceals the survivor for this many seconds.
@export var hide_cooldown := 10.0
## Hiding sessions shorter than this (crawling through) do not trigger the cooldown.
@export var hide_cooldown_min_session := 1.5
## Max concealed hides per individual cover per run (0 = unlimited).
@export var hide_max_per_cover := 3
## Overstaying also makes the survivor easy to smell: scent drops this many times faster.
@export var hide_exhausted_scent_factor := 3.0
## AI: leave the cover when this much concealment time is left.
@export var ai_hide_leave_margin := 1.5

@export_group("AI Utility Scores")
@export var think_interval := 0.2
@export var score_exit := 100.0
@export var score_breaker := 60.0
@export var score_take_keycard := 70.0
@export var score_hack := 65.0
@export var score_search := 38.0
@export var score_flee := 120.0
@export var score_hide := 50.0
@export var goal_hysteresis := 1.35  # was 1.2 (AI stuck-state fix: less goal flip-flopping)
## Once it starts fleeing or heads for an objective it keeps that goal this long (s) unless the
## new best is commit_override x better (a real emergency) or the goal is gone.
@export var goal_commit_time := 2.5
@export var goal_commit_override := 2.5

@export_group("AI Tactics")
@export var flee_sight_range := 26.0
@export var threat_memory := 4.0
@export var heard_threat_memory := 5.3
@export var hide_time_min := 4.0
@export var hide_time_max := 9.3
@export var flee_ring_min_tiles := 6
@export var flee_ring_max_tiles := 14
@export var flee_samples := 28
@export var flee_cover_bonus := 7.5
@export var flee_stash_bonus := 9.4
## Penalty (metres) for flee points that lie towards the hunter.
@export var flee_toward_hunter_penalty := 12.5
@export var flee_danger_penalty := 6.25
@export var hunter_avoid_weight := 20.0
@export var hunter_avoid_radius_tiles := 4
@export var boarded_door_base_cost := 10.0
@export var danger_path_weight := 3.0
@export var hide_search_radius_tiles := 7
@export var abort_hack_if_heard_close := true
@export var distance_score_falloff := 37.5
@export var exit_distance_falloff := 94.0
@export var path_cost_estimate_factor := 1.3
@export var flashlight_sweep_deg := 25.0
@export var flashlight_sweep_speed := 2.0
@export var run_if_hunter_closer_than := 13.75
@export var repath_interval := 0.8
@export var waypoint_reach := 0.6
## Seconds before an objective that had no full path (e.g. behind a locked door) is tried again.
@export var unreachable_retry_time := 20.0
