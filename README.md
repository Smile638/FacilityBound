# FacilityBound

Incredibly early public version — expect bugs, lag, and glitches. etc.

Sound has been temporarily removed. Gameplay hearing (detection, the on-screen cue, and the visual heartbeat) is unchanged.

Full-3D stealth cat-and-mouse in a dark airport (Godot 4.7, Forward+, Jolt). A survivor must escape; a hunter must catch them. Both sides can be AI, and both learn
from every run (separate memory from the 2D game).

## Modes (main menu)
| Mode | Controls |
|---|---|
| **You survive** (vs AI hunter) | First person: mouse look/aim (the flashlight follows your view, crouch lowers your eyes), WASD move (camera-relative), Shift run (loud), Ctrl/C crouch (silent, crawl under low covers), F flashlight, hold E interact, Esc menu |
| **You hunt** (vs AI survivor) | First person: mouse look, WASD move, Shift dash (x1.5; speed keeps building in straight lines, head-on wall hit = stun + reset), hold E re-board smashed doors / pry keycard doors, Esc menu. You see in red predator night vision (limited range, reaches further ahead, fog), see the survivor's flashlight beam from afar and smell the scent trail |
| **Spectate** (AI vs AI) | Tab camera (through the survivor's eyes / through the hunter's eyes / overhead overview), R reveal all, 1-4 time scale (1x/2x/4x/8x), auto-restarts so the memory trains |

Click the game window to capture the mouse again; console `mouse` toggles capture.
Backtick (`) opens LimboConsole: `mode 0|1|2`, `reveal`, `memory`, `reset_memory`, `restart`, `menu`,
`power`, `keycard`, `ai_debug` (3D path + goal lines), `speed <x>`, `mouse`, `camera 0|1|2` (spectate).

| **Parallel training** | Menu button, console `train [n]` or `-- --training[=N]`: N AI-vs-AI matches run at once as separate worker processes, restart forever, and merge into one learning memory. Dashboard shows per-instance status + aggregate stats and tactic weights; Watch opens an instance in a window. Settings in game_rules.tres "Parallel Training" (instances 4, sim speed 4x, render off). `--training-duration=S` auto-stops (headless verification). |

## Hiding limit
Low covers only conceal for `hide_max_duration` (8 s) in a row; then the cover is "blown" (normal hunter sight, scent
drops 3x faster) until you leave. Leaving starts a `hide_cooldown` (10 s) in which no cover hides you, and each cover
works at most `hide_max_per_cover` (3) times per run. HUD shows "HIDDEN x.xs left" / "COVER BLOWN" / "hide in Ns" (nothing when hiding is ready).
The AI survivor leaves cover before the limit and skips covers it can't use. All in survivor_stats.tres "Hiding Limit".

## Look
- Survivor view: near-black ambient, dark fog (+ volumetric fog on Forward+), vignette, exposure; after the breaker the
  lamps (scaled) and slightly higher ambient lift it but it stays moody. game_rules.tres "Survivor Darkness" groups.
- Hunter: big red elongated aura (glow shell + red light, seen when the survivor perceives it), red night vision.
  hunter_stats.tres "Aura" / "Night Vision Light". The survivor's flashlight draws a visible beam cone for the hunter / spectators.

## Hearing cue (HUD)
No persistent direction labels. When your character actually hears a sound, a soft glow appears at the
matching screen edge (top = front, bottom = back, left, right), brighter for close sounds, dimmer for mid
range, fading over ~1.5 s. Still only 4 directions, never a pinpoint. Same for the hunter and for the
spectator's "eyes" cameras. Settings: `game_rules.tres` > Hearing Cue (enabled, fade time, max opacity,
mid factor, colour, depth). The controls help line and mode name fade after `hud_help_seconds`.
Console: `test_cue <0-3> [close]` emits a test sound around you.

## Doors (art)
Each door prefab (`scenes/prefabs/boarded_door|keycard_door|exit.tscn`) has a `Pivot` with the leaf, two printed
faces, nailed planks (generated from `plank_count`), a lintel filling the wall above the doorway, keycard readers
with status LEDs + a small glow light on both sides, and big "EXIT N/S" signs. LED: dim red = no power,
red = locked, green = open, amber = pried. Smashed boarded doors leave splintered stubs and a plank on the floor.
Materials (editable StandardMaterial3D): `res://art/materials/door_*.tres`; textures: `res://art/textures/`
(regenerate with `python3 tools/gen_textures.py`). `tools/door_showcase.gd` renders close-up screenshots.

## Audio
Playback is temporarily stripped: there are no sound assets or `Sfx` autoload in this tree. Gameplay
hearing is unchanged (`SoundBus` still broadcasts noises so survivors, the hunter, and the AI can
detect footsteps, smashes, hacks, and so on; the on-screen hearing cue still works).

## Licences of assets
All textures (`art/textures/*.png`) were generated procedurally for this project by
`tools/gen_textures.py` (no third-party assets). They are released under CC0 1.0 (public domain
dedication). Font in the textures: DejaVu Sans Bold (free licence, glyphs only rasterised into the
PNGs). Sound effects were generated the same way (`tools/gen_sounds.py`) and are temporarily removed.

## Escape rules (same as 2D)
1. Restore **one breaker** (3 on the map). Power turns on the terminal lamps (survivor's view only).
2. Find the **keycard** (hidden at one of several spots).
3. **Hack 2 of the 4 live panels** (hidden among more spots; need power; slow, faint noise, the hacker can be seen from far).
4. Open the **North or South exit** (needs power + keycard + 2 hacks).
- Keycard doors: shortcuts and stash rooms you can close behind you (the hunter pries them slowly and loudly).
- Boarded doors start sealed: the survivor smashes them (very loud), the hunter can re-board them.

## 3D specifics
- World is the 2D layout on the XZ plane: 1 tile = 2 m, map 200 x 144 m. Actors are floating
  CharacterBody3D capsules at y = 0 (no gravity needed). Collision layers as in 2D: 1 walls, 2 low covers, 4 doors.
- Real heights: walls 4 m, fuselages 3.4 m, crates 2 m, benches / carts / wings are low covers 1.2-1.3 m
  tall with ~1 m of clearance; a crouched survivor (0.8 m capsule) crawls under, the hunter cannot.
- Line of sight = physics ray at eye height (walls + closed doors block, covers do not).
- Lighting: WorldEnvironment swapped per viewer (`res://art/env_*.tres`: dark ~90%, powered, hunter night vision,
  spectate, reveal). Survivor flashlight = SpotLight3D with shadows, dark vision = short OmniLight3D.
  Hunter night vision = green environment + fog + shadowed OmniLight3D (only for a human hunter).
  PowerLamp prefabs (OmniLight3D, group `power_lights`) switch on with the breaker.
- The opponent's body is hidden unless your character can actually perceive it (same rules as the AI uses).
- Balance note: 3D speeds are realistic-ish (hunter 6.3 m/s, walk 5.4, run 8.3, crouch 2.9), i.e. 0.75x the 2D
  game in tiles per second, so durations (interaction times, memories, scent age, stun, ramp) are scaled x4/3
  to keep the 2D balance; round time 480 s.

## Balancing: res://balance/
`hunter_stats.tres`, `survivor_stats.tres`, `prop_stats.tres`, `game_rules.tres` (now also environments and
cameras), `learning_config.tres` - every number is an @export in grouped Resources, edited in the inspector.

## Scenes (everything is a node)
- `scenes/main_menu.tscn`, `scenes/game.tscn` (World Node3D: Airport, ScentTrail MultiMeshInstance3D, Survivor, Hunter,
  CameraRig (Yaw/Pitch/SpringArm3D/Camera3D), WorldEnvironment, DebugOverlay, HUD), `scenes/ui/hud.tscn`.
- `scenes/airport.tscn`: only placed prefab instances: Zones (floors + Label3D titles), Walls, Obstacles, LowCovers,
  Doors, Objectives (Breakers, KeycardSpots, PanelSpots), Spawns (Marker3D in `survivor_spawn` / `hunter_spawn`), PowerLamps.
- `scenes/prefabs/`: wall, low_cover, zone, boarded_door, keycard_door, exit, breaker, keycard, hack_panel, power_lamp, survivor, hunter.
Walls/covers/doors/zones are `@tool`: change `size` in the inspector and collision + mesh follow. The AI grid is
rasterised from these nodes at runtime, so editing Airport.tscn changes the AI's map.

## Architecture
Same as the 2D game, ported to Vector3: autoloads `Game`, `LearningMemory`, `SoundBus` (+ `LimboConsole`,
`_mcp_game_helper`); `scripts/actors` (Actor/Survivor/Hunter), `scripts/ai` (utility AI brains on per-agent
AStarGrid2D over the XZ grid), `scripts/game` (World, NavGrid, ScentTrail, CameraRig), `scripts/props`, `scripts/ui`.
Learning memory: `user://facilitybound_memory.json` (Windows: `%APPDATA%/Godot/app_userdata/FacilityBound/`).

## Dev helpers
- `tools/check_scripts.gd` - headless compile check of all scripts.
- `Godot --path . -- --mode=1 --time-scale=4 --smoke-report`; `--screenshot=<png> --shot-delay=6 --camera=0|1|2 --reveal`.
- `tools/make_balance_resources.gd` - recreates missing balance .tres files.
- `tools/gen_scenes.py` (+ `map_layout.py/.txt`) - one-time generator of the prefabs, game.tscn and the first airport.tscn.
