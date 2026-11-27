class_name LearningConfig
extends Resource
## Reward / punishment and learning-rate settings. Edit res://balance/learning_config.tres.

@export_category("Learning")
@export_group("Rewards")
## Hunter reward for a catch (survivor gets the negative).
@export var catch_reward := 1.0
## Hunter punishment for an escape (survivor gets the positive).
@export var escape_punish := 1.0
## Hunter reward when time runs out (survivor gets the negative).
@export var timeout_hunter_reward := 0.5

@export_group("Update")
@export var learning_rate := 0.3
## Pull of every weight back toward 1.0 each run (forgetting).
@export var regression_to_neutral := 0.02
@export var weight_min := 0.3
@export var weight_max := 3.0
## Old heat is multiplied by this before a run's heat is added.
@export var heat_decay := 0.85
@export var catch_heat_amount := 6.0
@export var objective_heat_amount := 3.0
@export var sighting_heat_amount := 2.0
@export var history_length := 30

@export_group("Reflection")
## Largest tactic-weight nudge one post-game reflection may apply (per tactic, per run).
@export_range(0.0, 0.3) var reflection_step := 0.05
## Reflections kept inside the memory JSON (all are also appended to user://facilitybound_reflections.log).
@export var reflections_kept := 20
## Heat a reflection may add at one location (bounded).
@export var reflection_heat_max := 2.0

@export_group("Win Rate Display")
## Runs in the rolling "last N runs" strip.
@export var winrate_recent_runs := 20
