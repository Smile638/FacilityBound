class_name GameRules
extends Resource
## Match rules, lighting, cameras and scent. Edit res://balance/game_rules.tres.

@export_category("Rules")
@export_group("Match")
## Seconds before the run times out (counts as a hunter win at reduced reward).
## 20 minutes: 4v1 tests averaged ~13 minutes to leave; Blood Moon starts ~3 minutes after that average, and this timeout sits well after the event.
@export var round_time := 1200.0

@export_group("Blood Moon (endgame punishment)")
## Host-authoritative start time (seconds). Set from the measured average match length plus lenience.
## The hard timeout (round_time) must sit well after this so the event can play out.
@export var blood_moon_time := 960.0
## Extra seconds past the measured average used to choose blood_moon_time.
@export var blood_moon_lenience := 180.0
## Warning countdown before the event (seconds).
@export var blood_moon_warn := 20.0
## Extreme dark-crimson fog: survivors see only a few metres.
@export var blood_moon_fog_density := 0.32
@export var blood_moon_fog_color := Color(0.42, 0.02, 0.04)
@export var blood_moon_volumetric_density := 0.28
@export var blood_moon_volumetric_albedo := Color(0.35, 0.02, 0.03)
@export var blood_moon_ambient_energy := 0.02
@export var blood_moon_exposure := 0.55
## Survivor flashlight reach scale (choked so they can barely see what's in front of them).
@export var blood_moon_flashlight_scale := 0.22
@export var blood_moon_view_range := 4.0
@export var hacks_required := 4
@export var active_panels := 6
@export var active_keycards := 1
## Maps with power rooms (breakers that have a `room`, e.g. Freight Depot): "one_room" = each match
## one random power room gets all its breakers live, the other rooms stay dark and empty;
## "per_breaker" = each live breaker is picked on its own (random room, random spot in it).
## Breakers without a room (the Airport) are always live.
@export_enum("one_room", "per_breaker") var breaker_mode := "one_room"
## Live breakers in "per_breaker" mode (one_room uses every spot of the chosen room).
@export var active_breakers := 3
@export var spectate_restart_delay := 5.0
@export var heat_sample_interval := 1.0

@export_group("Darkness (WorldEnvironment per viewer)")
## Base survivor environment (the Survivor Darkness values below are applied on top of it).
@export var dark_environment: Environment = preload("res://art/env_dark.tres")
## Kept for reference / custom setups; the powered survivor view is built from dark_environment
## with the "after breaker" values below.
@export var powered_environment: Environment = preload("res://art/env_powered.tres")
## Hunter view (human hunter or spectating through its eyes): red predator night vision with fog.
@export var hunter_environment: Environment = preload("res://art/env_hunter_nv.tres")
@export var spectate_environment: Environment = preload("res://art/env_spectate.tres")
@export var reveal_environment: Environment = preload("res://art/env_reveal.tres")

@export_group("Survivor Darkness (before breaker)")
## Near-black ambient: only the flashlight cone and the faint dark vision reveal anything.
@export var survivor_ambient_energy := 0.012
@export var survivor_ambient_color := Color(0.35, 0.4, 0.55)
## Survivor view is pure darkness: no distance fog and no volumetric fog by default (fog read as
## haze, not darkness). Darkness comes only from the low ambient light + exposure; the flashlight
## and lamps light things up and everything else stays black. Turn these back on to bring haze back.
@export var survivor_depth_fog := false
@export var survivor_fog_density := 0.045
@export var survivor_fog_color := Color(0.008, 0.01, 0.016)
## Forward+ only: volumetric fog makes the flashlight beam visible and thickens the air.
@export var survivor_volumetric_fog := false
@export var survivor_volumetric_density := 0.03
@export var survivor_volumetric_albedo := Color(0.55, 0.55, 0.6)
@export_range(0.0, 1.0) var survivor_vignette := 0.6
@export_range(0.05, 1.0) var survivor_vignette_softness := 0.5
@export var survivor_exposure := 0.9

@export_group("Survivor Darkness (after breaker)")
## Lamps brighten things somewhat but it stays moody.
@export var powered_ambient_energy := 0.06
@export var powered_fog_density := 0.022
@export var powered_volumetric_density := 0.015
@export_range(0.0, 1.0) var powered_vignette := 0.4
@export var powered_exposure := 1.0
## Multiplier on every PowerLamp's light energy once the breaker is on.
@export var powered_lamp_energy_scale := 0.7

@export_group("Parallel Training (replay mode)")
## AI-vs-AI match instances run at the same time (separate worker processes).
@export_range(1, 32) var training_instances := 4
## Simulation speed of every instance (time scale; physics tick rate is raised to match).
@export var training_sim_speed := 4.0
## false = workers run headless (fastest); true = each worker opens a small window.
@export var training_render := false
## Window size for rendered / watched workers.
@export var training_window_size := Vector2i(640, 360)
## Real seconds between a finished run and the next one in a worker.
@export var training_restart_delay := 0.3
## How often workers report status (real seconds).
@export var training_status_interval := 1.0
## A worker quits on its own if the dashboard stops heart-beating this long (real seconds).
@export var training_orphan_timeout := 6.0
## An instance that dies WITHOUT the user closing it (a crash) is relaunched at most this many
## times. An instance window the user closes is never relaunched.
@export_range(0, 5) var training_crash_respawns := 1
## "Watch live" (training panel): one extra AI-vs-AI match in a window, next to the training
## instances (which keep running untouched). Tab / V or the on-screen button switch between the
## monster's and the survivor's eyes mid-match. Its result is merged once, like any instance.
@export var watch_window_size := Vector2i(1280, 720)
## Real-time speed of the watched match (1 = normal speed; 1-4 keys still change it while watching).
@export var watch_speed := 1.0
## POV the live watch opens on: 1 = monster, 0 = survivor.
@export_range(0, 1) var watch_start_pov := 1

@export_group("Scent Trail")
@export var scent_max_age := 40.0
@export var scent_max_nodes := 500
@export var scent_dot_radius := 0.15
@export var scent_color := Color(1.0, 0.55, 0.1)
## A human hunter sees scent within smell range x this.
@export var scent_view_range_factor := 2.5

@export_group("Cameras (first person)")
@export var mouse_sensitivity := 0.0025
@export var pitch_min_deg := -80.0
@export var pitch_max_deg := 80.0
@export var camera_fov := 75.0
## How fast the eye height follows crouching / standing.
@export var eye_height_lerp := 10.0
## Spectate "through the AI's eyes": slight downward look and how fast it turns with the agent.
@export var ai_eyes_pitch_deg := -6.0
@export var spectate_follow_lerp := 6.0
@export var overview_height := 115.0
## First-person body: looking down shows your own legs and feet (hips down, driven by the normal
## animations); head, torso and arms stay hidden on the culled body layer. The visible body is moved
## back this far (m) while you look through its eyes, so the knees/feet sit below and ahead of the
## camera instead of around it. The full-body shadow is unchanged.
@export var fp_show_legs := true
@export var fp_body_back_survivor := 0.2
## Crouched / crawling the knees come up close to the eyes: the body sits further back.
@export var fp_body_back_survivor_crouch := 0.5
@export var fp_body_back_monster := -0.35  # item 37: on top of hunter_stats.model_back_offset 0.55 -> feet 0.2 m behind the eyes

@export_group("Hearing (both agents)")
## Sounds closer than this fraction of their (muffled) radius are reported as "close".
@export var hearing_close_fraction := 0.4
## How far away the AI guesses a "close" / "mid" sound is (it only knows a direction quadrant).
@export var guess_close_min := 4.4
@export var guess_close_max := 9.4
@export var guess_mid_min := 12.5
@export var guess_mid_max := 21.25
@export var guess_spread_deg := 35.0
@export var hearing_memory_events := 12
## (Legacy) how long a heard direction counts as "recent" for the hearing cue.
@export var hud_sound_flash_time := 1.2

@export_group("Hearing Cue (player HUD)")
## Soft glow at the screen edge (top = front, bottom = back, left, right) only when a sound is heard.
@export var hearing_cue_enabled := true
## Seconds for a cue to fade out completely.
@export_range(0.2, 5.0, 0.05) var hearing_cue_fade_time := 1.5
## Opacity of a "close" sound at its peak.
@export_range(0.0, 1.0, 0.01) var hearing_cue_max_opacity := 0.5
## Mid-range sounds peak at this fraction of max opacity.
@export_range(0.0, 1.0, 0.01) var hearing_cue_mid_factor := 0.7
@export var hearing_cue_color := Color(0.85, 0.9, 1.0)
## Depth of the glow band as a fraction of the screen.
@export_range(0.05, 0.5, 0.01) var hearing_cue_depth := 0.2

@export_group("HUD")
## The controls help line fades out after this many seconds (0 = always shown).
@export var hud_help_seconds := 10.0

@export_group("Audio")
## Bus volumes in dB (buses: Master, SFX, Ambient, UI; see res://default_bus_layout.tres).
@export_range(-60.0, 12.0, 0.5) var master_volume_db := 0.0
@export_range(-60.0, 12.0, 0.5) var sfx_volume_db := 0.0
@export_range(-60.0, 12.0, 0.5) var ambient_volume_db := -6.0
@export_range(-60.0, 12.0, 0.5) var ui_volume_db := -3.0
## 3D sounds are audible out to (noise radius x this). Gameplay hearing is unaffected.
@export var audio_distance_factor := 1.6
## Heartbeat (survivor view only): starts when the hunter is within this many metres.
@export var heartbeat_range := 26.0
@export var heartbeat_slow_interval := 1.1
@export var heartbeat_fast_interval := 0.38
@export_range(-60.0, 12.0, 0.5) var heartbeat_volume_db := -2.0
## Ambient airport drone volume before / after the breaker (dB on top of the Ambient bus).
@export var ambient_drone_db := -10.0
@export var ambient_powered_hum_db := -14.0
