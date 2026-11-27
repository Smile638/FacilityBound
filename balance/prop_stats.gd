class_name PropStats
extends Resource
## Balance values for every interactive prop (metres, seconds). Edit res://balance/prop_stats.tres.

@export_category("Props")
@export_group("Boarded Door")
@export var smash_time := 3.2
@export var smash_noise_radius := 42.5
@export var smash_final_noise_radius := 45.0
@export var smash_noise_interval := 0.8
@export var reboard_time := 4.0
@export var reboard_noise_radius := 18.75
@export var reboard_noise_interval := 0.8
## Hunter cannot re-board while the survivor is this close to the doorway.
@export var reboard_block_radius := 2.5

@export_group("Keycard Door")
@export var swipe_time := 0.8
@export var swipe_noise_radius := 12.5
@export var pry_time := 6.7
@export var pry_noise_radius := 28.75
@export var pry_final_noise_radius := 31.25
@export var pry_noise_interval := 0.8
@export var hunter_pry_path_cost := 14.0
@export var survivor_keycard_path_cost := 2.0

@export_group("Exit Door")
@export var exit_open_time := 12.0
@export var exit_noise_radius := 18.75
@export var exit_noise_interval := 1.33

@export_group("Door Motion")
## Keycard doors split down the middle and slide sideways into the wall pockets (seconds).
@export var keycard_slide_open_time := 0.9
@export var keycard_slide_close_time := 1.1
## A pried (broken) keycard door jams this far open (fraction of the full slide).
@export var pried_jam_open := 0.85
## Exit doors are roll-up shutters: seconds to roll fully up into the header after opening.
@export var exit_rollup_time := 5.0
## While the survivor holds "open exit" the shutter strains up to this fraction.
@export var exit_strain_lift := 0.25
## A sliding door counts as physically clear (AI stops waiting, collision off) from this
## open fraction on; below it the moving leaves block.
@export var door_clear_fraction := 0.8

@export_group("Breaker")
@export var breaker_time := 8.0
@export var breaker_hum_radius := 11.25
@export var breaker_hum_interval := 1.33
@export var breaker_clunk_radius := 56.0

@export_group("Keycard")
@export var keycard_pickup_time := 3.0

@export_group("Hack Panel")
@export var hack_time := 22.0
@export var hack_noise_radius := 14.4
@export var hack_noise_interval := 1.6
@export var hack_complete_noise_radius := 16.25

@export_group("Interaction")
@export var objective_interact_range := 2.1
@export var door_interact_extra_range := 1.9

@export_group("Low Cover")
@export var survivor_cover_path_cost := 1.5
