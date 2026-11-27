class_name HunterStats
extends Resource
## All hunter balance values (metres, seconds). Edit res://balance/hunter_stats.tres in the inspector.

@export_category("Hunter")
@export_group("Movement")
@export var base_speed := 7.0  # m/s reference (23 ft/s): animation ratio, stun, footsteps, AI. Was 9.0 (item 33); LEGACY 5.3
## Momentum: when the hunter starts moving (any W/A/S/D input, or any nonzero AI move intent) it
## moves at this speed (m/s)...
@export var momentum_start_speed := 3.5
## ...and accelerates to this cap (m/s; only the dash goes faster)...
@export var momentum_max_speed := 10.5
## ...over this many seconds while it keeps moving in any direction. Turning / switching direction
## never reduces it; only stopping entirely (no movement input), a dash, a stun or a catch resets it.
@export var momentum_ramp_time := 6.0
## false = linear ramp, true = ease-out (fast at first, gentle near the cap).
@export var momentum_ease_out := false
## AI hunter: maximum turn rate (degrees per second) toward its chosen heading. No smoothing.
@export var ai_turn_rate_deg := 300.0
@export var body_turn_speed := 12.0

@export_group("Sprint (stamina)")
## Hold Shift / L3 (AI: when chasing): the top speed rises from the momentum cap
## (momentum_max_speed = 10.5 m/s) to sprint_speed. Sprint reaches it within
## sprint_rampup seconds from any momentum (and eases back over sprint_rampdown when released).
@export var sprint_speed := 12.8  # m/s (42 ft/s): above the survivor's full sprint 12.45, below the old 13.5 cap
@export var sprint_rampup := 1.0
@export var sprint_rampdown := 0.8
## Stamina: a full bar lasts this many seconds of sprinting...
@export var stamina_sprint_seconds := 6.0
## ...and refills from empty in this many seconds, starting this long after the last sprint.
@export var stamina_refill_seconds := 8.0
@export var stamina_regen_delay := 1.0
## Run it dry and sprint locks until stamina is back to this fraction.
@export_range(0.0, 1.0) var stamina_unlock_frac := 0.3
## AI: sprints while chasing a seen survivor (or closing in for a dash / vent grab) when it is
## within this range and the stamina is above ai_sprint_min_stamina; otherwise saves it.
@export var ai_sprint_range := 30.0
@export_range(0.0, 1.0) var ai_sprint_min_stamina := 0.15

@export_group("Dash (ability)")
## Seconds between dash triggers (counted from the trigger).
@export var dash_cooldown := 15.0
## Uncancellable wind-up: the hunter is planted and can still aim.
@export var dash_windup := 2.0
## The dash itself: heading, mouse and camera locked; it runs in a straight line until it hits a
## wall (stun), catches the survivor, or this safety limit (seconds).
@export var dash_max_duration := 6.0
## Dash speed (m/s): jumps to dash_start_speed after the wind-up (35 m/s)...
## The dash does not use stamina.
@export var dash_start_speed := 35.0
## ...and ramps linearly to dash_peak_speed over dash_ramp_time seconds, then holds.
@export var dash_peak_speed := 45.5
@export var dash_ramp_time := 1.5
## Max distance (m) moved per collision sub-step while dashing (no tunnelling at peak dash).
@export var dash_substep := 0.3
## Extra catch range (m) while dashing.
@export var dash_catch_range_bonus := 0.5
## A dash that ends without a stun leaves the hunter at full momentum (the passive cap).
@export var dash_keeps_momentum := true
## LEGACY: dash_duration 2.5, dash_multiplier 1.5, dash_ramp_per_second 0.4.
## Spine spikes (v9 reshaped body): count along the back from the hips to the neck base, and overall
## size (1 = mid-back spike ~0.55 m, neck/tail ends ~0.2 m). Visual only; hidden in its own FP view.
@export_range(0, 16) var spine_spike_count := 10
@export_range(0.0, 3.0) var spine_spike_scale := 1.0
## Resting eye glow: a faint red emissive tint (visual only - not part of the light/visibility model).
## Readable across the whole map: bright emissive, fog-free + unshaded, plus a soft additive halo per
## eye that never shrinks below eye_halo_min_px on screen. Walls still hide it (depth-tested).
@export var eye_glow_color := Color(1.0, 0.12, 0.08)
@export_range(0.0, 6.0) var eye_glow_energy := 2.8
@export var eye_halo_size := 0.09      # halo diameter in metres up close
@export var eye_halo_min_px := 4.0     # minimum halo diameter on screen (pixels) at long range
## Tell during the wind-up: the eyes burn red and the aura light is multiplied by this.
@export var dash_tell_aura_boost := 2.5
## The wind-up is also a sound (radius in metres) - the survivor can hear it coming.
@export var dash_tell_noise_radius := 20.0

@export_group("Look")
enum MonsterVariant { ORIGINAL, DARK }
## Which monster body to use: ORIGINAL = ash/bone-gray (scenes/prefabs/monster_model.tscn, the
## default), DARK = same body, near-black and heavily textured (monster_model_dark.tscn).
@export var monster_variant: MonsterVariant = MonsterVariant.ORIGINAL
@export_group("Size / Stooping")
## Monster height as a multiple of the survivor's standing height (survivor_stats.stand_height).
## Hunched body (item 37) moved back this far (m) over the collision capsule so the head and
## shoulders don't stick far out in front of it (feet end up a little behind the capsule centre).
@export var model_back_offset := 0.55
@export_range(2.0, 3.0) var height_scale_vs_player := 2.75  # item 37: was 2.5 (4.5 m); 2.75 = 4.95 m
## While stooped under a doorway lintel, speed is scaled by (stoop_speed / base_speed).
## Default 5.25 m/s is 0.75 x base_speed 7: the same 25% cut as before, applied to whatever
## the monster is doing (momentum, sprint, or dash). A single fixed cap could not keep
## sprint/dash stoop identical, so this is the reference speed that sets the ratio.
@export var stoop_speed := 5.25
## Switches to the stooped pose when this close (metres) to a doorway it is too tall for.
@export var stoop_distance := 2.2

@export_group("Wall Impact / Stun")
## Minimum speed (x base speed) for a wall hit to stun.
@export var stun_min_speed_factor := 1.25
## How head-on the hit must be (dot of velocity and wall normal, -1 = dead on).
@export_range(-1.0, 0.0) var stun_head_on_dot := -0.6
@export var stun_base_seconds := 0.93
@export var stun_seconds_per_speed_factor := 0.16
@export var stun_min_seconds := 1.07
@export var stun_max_seconds := 4.0
@export var crash_noise_radius := 26.0

@export_group("Catch")
## Used as the close-contact / dash-impact reach (metres). Walking into a survivor no longer catches them.
@export var catch_range := 1.1
## Brief invulnerability after a hit so one swing or dash cannot apply damage twice.
@export var hurt_grace := 0.35

@export_group("Attacks")
@export_subgroup("Light attack — Swing / Swipe (Left Click)")
@export var light_damage := 35.0
@export var light_windup := 0.22
@export var light_active := 0.16
@export var light_recover := 0.28
@export var light_cooldown := 0.85
@export var light_range := 3.6
@export var light_arc_deg := 110.0
@export var light_knockback := 2.8
@export var light_noise_radius := 10.0

@export_subgroup("Heavy attack — Stomp / Kick (Q / Middle Mouse, standing)")
@export var heavy_damage := 58.0
@export var heavy_windup := 0.55
@export var heavy_active := 0.18
@export var heavy_recover := 0.45
@export var heavy_cooldown := 1.65
@export var heavy_range := 2.6
@export var heavy_arc_deg := 120.0
@export var heavy_knockback := 6.5
@export var heavy_noise_radius := 16.0

@export_subgroup("Sprint heavy — in-stride drive (Heavy Attack while sprinting)")
## Must be sprinting at least this fraction of sprint_speed to use the sprint-heavy instead of the standing stomp.
@export var sprint_heavy_min_speed_frac := 0.85
@export var sprint_heavy_damage := 78.0
## Grounded wind-up: the monster keeps running forward (no plant, no freeze). Seconds.
@export var sprint_heavy_windup := 0.75
@export var sprint_heavy_active := 0.22
@export var sprint_heavy_recover := 0.7
@export var sprint_heavy_cooldown := 2.4
@export var sprint_heavy_range := 3.2
@export var sprint_heavy_arc_deg := 140.0
@export var sprint_heavy_knockback := 8.5
## Fraction of current speed kept during the wind-up (momentum carries through).
@export var sprint_heavy_windup_speed_keep := 0.82
@export var sprint_heavy_noise_radius := 18.0

@export_subgroup("Dash impact")
@export var dash_impact_damage := 70.0
@export var dash_impact_knockback := 5.0

@export_subgroup("Vent grab")
## A landed vent grab deals this instead of an instant catch; 0 HP still eliminates.
@export var vent_grab_damage := 70.0

@export_subgroup("Duct drop (overhead landing)")
## Tight core directly under the landing, hard to land: horizontal radius (m). Deals a full-HP crush.
@export var duct_drop_direct_radius := 0.95
@export var duct_drop_direct_damage := 100.0
## Outer glancing ring (m). Walls block splash (LOS from the landing point).
@export var duct_drop_splash_radius := 2.3
## Damage at the inner edge of the splash ring (just outside the crush radius).
@export var duct_drop_splash_max := 70.0
## Damage at the outer edge of the splash ring. Never a 100-HP one-shot from full health.
@export var duct_drop_splash_min := 45.0
@export var duct_drop_knockback := 7.0
## Brief movement penalty after landing (seconds).
@export var duct_drop_land_slow := 0.0
@export var duct_drop_land_speed_scale := 0.55

@export_subgroup("Ceiling duct travel")
@export var duct_entry_time := 2.0
@export var duct_travel_speed := 16.0
@export var duct_step_interval := 0.28
@export var duct_step_noise_radius := 28.0
@export var duct_exit_warning := 1.35
@export var duct_cooldown := 8.0
@export var duct_enter_range := 1.8

@export_subgroup("Blood Moon power-up (punishment, not a fair fight)")
## Speed / acceleration surge: survivors cannot fairly outrun or loop the monster.
@export var blood_speed_mult := 1.85
## Stamina drain multiplier (near-endless sprint).
@export var blood_stamina_drain_mult := 0.08
@export var blood_stamina_regen_mult := 4.0
## Standing attacks chunk or down in 1–2 hits (light 35 x this, heavy 58 x this).
@export var blood_damage_mult := 2.2
## Sprint-heavy and dash become outright lethal (100+).
@export var blood_sprint_heavy_damage_mult := 1.35
@export var blood_dash_damage_mult := 1.5
## Attack / dash / duct cooldown scale (lower = faster).
@export var blood_cooldown_mult := 0.35
@export var blood_duct_travel_mult := 1.8
@export var blood_duct_warning := 0.4
@export var blood_duct_land_slow := 0.0
@export var blood_hear_mult := 2.2
@export var blood_detect_mult := 2.0
## Pry / bust / reboard duration scale — doors barely stall it.
@export var blood_door_time_mult := 0.25
## Blood Moon only (monster view): heartbeat-tied through-wall dots. No radar, dial, or sweep is drawn.
## A survivor's crimson dot stamps only on that survivor's heartbeat beat, frozen at their exact
## 3D spot until the next beat. Off completely in regular play. Survivor nearby-heartbeat audio is unchanged.
## Near interval matches the survivor audio curve (game_rules.heartbeat_fast_interval) when the monster is on top of them.
@export var blood_beat_near_interval := 0.38
## Slow baseline interval when the survivor is blood_beat_range (or farther) across the building.
@export var blood_beat_far_interval := 3.0
## Metres at which the far (slow) interval is reached. Inside game_rules.heartbeat_range the cadence
## matches the survivor's own heartbeat curve exactly; beyond that it eases out to the far interval.
@export var blood_beat_range := 96.0
## How long a stamped dot stays visible (seconds). Long enough to last a far beat, then fade.
@export var blood_beat_fade := 3.2
@export var blood_eye_energy_mult := 2.4
@export var blood_aura_mult := 2.2

@export_group("Door Bust (wooden / boarded doors)")
## Running into a sealed WOODEN (boarded) door at or above this fraction of the full non-dash top
## SPRINT speed (sprint_speed) busts it open: 0.75 x 12.8 = 9.6 m/s. (A run at momentum_max_speed
## 10.5 m/s is also over it; sprinting gets there within about a second from any speed.) A dash always busts.
## Measured on real ground speed (pushing against the door from a standstill never busts it).
@export_range(0.0, 1.5) var door_bust_speed_frac := 0.75
## Speed kept after busting through (running): 0.8 = loses 20 % of the current speed. No stun.
@export_range(0.0, 1.0) var door_bust_speed_keep := 0.8
## How far ahead (metres past the body radius + this frame's travel) the bust check looks.
@export var door_bust_probe := 0.35
## Noise of the bust (heard by the survivor like a smash).
@export var door_bust_noise_radius := 40.0
## AI: plan routes through sealed wooden doors when its real speed is at least this fraction of the
## bust speed (it keeps building momentum on the way); extra path cost of such a door cell.
@export var ai_bust_plan_speed_frac := 0.95
@export var ai_bust_path_cost := 3.0
## AI: busted-open door worth closing (re-boarding) - score multiplier when the survivor used it
## or it is on the survivor's likely route to an exit.
@export var reboard_useful_mult := 1.8

@export_group("Vent Grab")
## A survivor crawling in a vent / crawl hole / crawl space but no deeper than this from the mouth
## (where the monster can stand) can be grabbed by a monster standing at that mouth. Deeper = safe.
@export var vent_reach_depth := 1.2
## The monster must be this close (body centre to the mouth point) to reach in.
@export var vent_mouth_range := 1.3
## Short reach animation; a landed grab deals vent_grab_damage (catch only at 0 HP).
@export var vent_grab_time := 0.35
## AI: go for a vent grab when the survivor is partly in a vent this close (metres).
@export var ai_vent_grab_range := 6.0

@export_group("Senses")
## Perception (line-of-sight) eye height - kept for balance; the camera uses the model's real eyes.
@export var eye_height := 1.6
## Range of the hunter's night-vision lights (they only light things this far; detection itself
## has no range cap - see Visibility).
@export var night_vision_range := 12.0
## LEGACY range-based sight (no longer used by Hunter.can_see_actor):
##   exposed_sight_range 20.0, under_cover_sight_range 2.9, crouch_moving_sight_factor 0.7,
##   crouch_still_sight_factor 0.55, flashlight_sight_factor 1.1
@export_subgroup("Visibility")
## Seen when (light on the survivor x stance multiplier x clear sight-ray fraction) >= this.
## Light units follow Godot's light falloff (energy x range window x distance^-attenuation).
@export var visibility_threshold := 0.4
## Stance multipliers on perceived visibility (standing + moving = 1).
@export var still_visibility_mult := 0.8
@export var crouch_moving_visibility_mult := 0.6
@export var crouch_still_visibility_mult := 0.45
## Ducked under a low cover that still hides them (hiding limit not used up).
@export var concealed_visibility_mult := 0.15
## The survivor's lit torch: light it throws back on themselves...
@export var flashlight_spill := 0.12
## ...and how much brighter its beam reads when it points at the hunter's eyes.
@export var flashlight_glare_mult := 3.0
## Optional perceived-brightness fade with distance: value / (1 + k x metres). 0 = off.
@export var distance_brightness_falloff := 0.0
@export var smell_range := 4.0
@export var smell_max_age := 15.0
## Multiplies every sound radius the hunter receives.
@export var hearing_multiplier := 0.95
## Fraction of a sound's radius that still carries through walls.
@export var wall_muffle := 0.55

@export_group("Noise")
@export var step_distance := 3.75
@export var step_noise_radius := 13.0
@export var dash_step_noise_radius := 24.0

@export_group("Night Vision Light (hunter view)")
@export var nv_light_energy := 1.6
@export var nv_light_color := Color(1.0, 0.35, 0.3)
## The night-vision light reaches this many times further ahead than around (elongated view).
@export var nv_forward_stretch := 1.6
@export var nv_forward_angle_deg := 55.0

@export_group("Aura (faint red glow on the ground)")
## No orb/shell around the body any more: just a dim red light pointing down from just above the
## feet, lighting a soft pool on the floor. Shadowed, so it never shows through walls.
@export var aura_color := Color(1.0, 0.08, 0.04)
## Radius of the red pool on the floor (metres).
@export var aura_radius := 2.5
## Brightness of the pool (keep low: only somewhat noticeable in the dark).
@export var aura_light_energy := 0.6
## Height of the glow source above the floor (metres).
@export var aura_light_height := 1.0
## Falloff toward the pool's edge (higher = softer, dimmer edge).
@export var aura_falloff := 1.6
## How far the AI survivor notices the faint floor glow in the dark (line of sight to the floor
## at the hunter's feet needed). 0 = never (AI only sees the hunter by dark vision / flashlight).
@export var aura_visible_range := 8.0

@export_group("AI Decisions")
## Fixed decision tick (seconds): senses + memory -> one explicit action (heading, move, dash,
## interact). Between ticks the hunter commits to that action (only wall collision overrides it).
@export var decision_interval := 0.25
## Write every decision to user://facilitybound_decisions.log (training debugging).
@export var log_decisions_to_file := false
## Decisions kept in memory for the debug overlay / post-game reflection.
@export var decision_log_size := 400
## Dash when the survivor is visible on a clear straight line between these distances.
@export var dash_min_target_distance := 6.0
## The survivor's predicted position after the wind-up must be within this and on a clear line.
@export var dash_max_target_distance := 45.0
@export_subgroup("Dash learning")
## AI: dash only while the learned success estimate for the situation is at least this...
@export_range(0.0, 1.0) var dash_min_success := 0.35
## ...except for this exploration chance (so a bad estimate can recover).
@export_range(0.0, 1.0) var dash_explore_chance := 0.15
## A dash counts as a success if it catches, if a catch follows within this many seconds, or if it
## ends (no stun) with the gap cut to at most dash_success_gap_frac of the starting gap.
@export var dash_success_window := 3.0
@export var dash_success_gap_frac := 0.5
## Older outcomes fade: each new outcome in a situation multiplies its old counts by this.
@export_range(0.5, 1.0) var dash_memory_decay := 0.95

@export_group("AI Utility Scores")
@export var score_chase := 100.0
@export var score_flank := 85.0
@export var score_intercept := 60.0
@export var score_track_scent := 70.0
@export var score_investigate := 55.0
@export var score_guard := 16.0
@export var score_patrol := 20.0
@export var score_reboard := 22.0
## A new goal must beat the current one by this factor to switch.
@export var goal_hysteresis := 1.2

@export_group("AI Tactics")
@export var lost_contact_memory := 5.0
@export var sound_memory := 5.5
@export var lead_time := 0.3
## Direct-path / straight-line ratio above which the hunter prefers flanking.
@export var flank_detour_ratio := 1.35
@export var flank_penalty := 8.0
@export var flank_radius_tiles := 3
@export var intercept_lead_tiles := 8
## Distance scale used when guessing which objective the survivor is heading for.
@export var goal_guess_distance_scale := 50.0
@export var dash_min_straight := 10.0
@export var brake_distance_factor := 0.35
@export var reboard_search_radius := 37.5
@export var reboard_min_quiet_time := 13.3
## After losing sight, search this many metres around the last seen / predicted position.
@export var search_radius := 14.0
## Max seconds to search a room with no new sight, sound or scent; then it leaves.
@export var room_search_time := 5.0
## Don't re-sweep a room it already left for this long, unless a clue points there.
@export var room_revisit_time := 30.0
## Keep chasing the predicted position this long after losing sight.
@export var chase_persist_time := 8.0
## After the chase runs out (or it arrives and still sees nobody), search nearby for this long.
@export var local_search_time := 3.5
## Typical glance length after arriving at a spot (seconds); actual peeks vary around this and look at real doorways / clues.
@export var peek_time := 0.7
## Don't go back to re-board or wait on the same door for this long.
@export var door_revisit_time := 20.0
@export_subgroup("Hunt variability")
## Softmax temperature when choosing among close tactics / targets (0 = always the top score).
@export var tactic_temperature := 0.7
## Chance to take a side route (extra cost on the straight corridor) instead of the shortest path.
@export_range(0.0, 1.0) var route_vary_chance := 0.55
## How hard those side-route penalties are.
@export var route_jitter := 6.0
## How strongly this match's hunting style (pursuer / flanker / interceptor / stalker) biases tactics.
@export_range(0.0, 1.0) var style_bias_strength := 0.35
@export_subgroup("Deliberation")
## Relative score gap below which two options count as a genuine fork: (best - second) / best.
## Clear winners (seeing someone, a loud close clue, a obvious chase) skip hesitation entirely.
@export var deliberation_gap := 0.22
## Longest weighing beat when the top options are nearly tied (seconds).
@export var deliberation_max := 1.35
## Shortest weighing beat when options are only slightly close.
@export var deliberation_min := 0.2
## Move throttle while weighing options (a cautious creep, not a dead stop).
@export var deliberation_creep := 0.32
## Typical listen / hold at a guard point (seconds); actual holds vary and look toward approaches.
@export var guard_hold_time := 2.0
@export var patrol_samples := 14
@export var patrol_recent_visit_time := 80.0
@export var patrol_random_weight := 0.35
@export var patrol_distance_penalty := 190.0
## The hunter pounces directly (no pathing) when the survivor is visible and closer than this.
@export var pounce_range := 12.0
@export var repath_interval := 0.6
@export var waypoint_reach := 0.6
