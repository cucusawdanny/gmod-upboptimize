# Ultimate Optimization - Seamless FPS Boost

**[Subscribe on the Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3838766985)**

Subscribe and forget. Higher and smoother frame rates in big fights (many NPCs, many physics props,
explosions), with nothing changed that you can see: no lower detail, no fading, no shorter corpses or decals, no
physics or AI changes. One deliberate exception: the oldest weapons dropped by dead NPCs are removed beyond 40
(`uopt_sv_droplimit`, 0 = off).

## Measured (2026-11-13, in game, addon toggled inside one fight)
i9-10900K, RTX 3080, 64 GB, 1920x1080, gm_flatgrass platform, whole fight in view, NPC drops capped at 40 on both
sides.

| Scene | Build | Stock avg / 1% / 0.1% | Addon avg / 1% / 0.1% | Worst frame |
|---|---|---|---|---|
| 25 Combine vs 25 rebels, 150 props | 64-bit | 52 / 37 / 32 | 102 / 65 / 55 | 31 -> 19 ms |
| same | 32-bit | 48 / 37 / 36 | 85 / 59 / 55 | 28 -> 18 ms |
| 30 Q3 bots + 12 vs 12 HL2, 100 props | 64-bit | 30 / 21 / 20 | 53 / 34 / 27 | 51 -> 38 ms |
| same | 32-bit | 29 / 21 / 20 | 47 / 30 / 26 | 50 -> 38 ms |

Q3 fight frames slower than 33 ms per 15 s: stock ~220-260, addon 0-3. Without a drop limit the HL2 fight sank from
53 to 12 fps within 3 minutes (dropped guns piling up). Parts alone: heavy synthetic Lua load worst frame 38 vs 67 ms;
JIT limits: 2500 hot functions 4.3x faster (both builds).

## What it does
| Part | What changes | Why it's free |
|---|---|---|
| Multicore rendering | `gmod_mcore_test 1` at every join (GMod doesn't save it) | Same picture, work on more cores. Crash guard: two crashes in a row with it on switch it off on that PC (`uopt_mcore_reset`) |
| Threaded bone setup | `cl_threaded_bone_setup 1`: NPC/player/ragdoll bones on several cores. Paused while any entity has a Lua BuildBonePositions callback; in multiplayer the viewmodel/hands bone cache is dropped before drawing (Facepunch #4496 flicker) | Same animation. +29% avg / +21% 1% low in the HL2 25v25 fight (in-fight A/B), ~+3% in the Q3 mix; 15-min soak no crash. Crash guard (`uopt_bones_reset`) |
| Frame-paced Lua GC (client + server) | Collection debt paid at the end of each frame/tick in 64 KB chunks under a 0.8 ms budget (grows with debt, max 6 ms); pause 150% | Same total collection work as stock, moved and smoothed |
| Raised LuaJIT limits | maxtrace 6000, maxmcode 16 MB, ... (stock 1000 / 512 KB, then everything is flushed) | Same code, kept compiled |
| NPC drop limit (server) | Newest 40 weapons/items dropped by dying NPCs kept, oldest removed | Old guns vanish (the one visible change). Spawned, map and picked-up items never touched |
| Server threading | `sv_parallel_*` on if present and off (already on in current GMod) | Identical network data |

Not done, on purpose: engine cache (`datacachesize` is blocked from Lua, and already 512 MB = Valve's max); NPC AI
cvars (defaults are already the optimising ones; NPC sight is O(n^2) in C++ with no cvar); anything visual.

## Settings
Spawn menu > Utilities > Performance > Ultimate Optimization. Console: `uopt_status`.

| ConVar | Default | |
|---|---|---|
| `uopt_cl_enable` / `uopt_sv_enable` | 1 | master switch per side |
| `uopt_cl_gc` / `uopt_sv_gc` | 2 | 0 engine default, 2 frame-paced (1 = tuned stock, measured worse) |
| `uopt_cl_gcpause` / `uopt_sv_gcpause` | 0 | Lua heap headroom % (0 = 150; 300 = more RAM, +7% avg, longer rare hitches) |
| `uopt_cl_jit` / `uopt_sv_jit` | 1 | raised LuaJIT limits |
| `uopt_cl_mcore` | 1 | multicore rendering |
| `uopt_cl_bones` | 1 | threaded bone setup |
| `uopt_sv_droplimit` | 40 | max weapons/items dropped by NPCs (0 = no limit) |
| `uopt_sv_engine` | 1 | server threading |

## Install
Subscribe on the Workshop, or clone this repository into `garrysmod/addons/`.

## License
GNU General Public License version 2 or later; see [LICENSE](LICENSE). Credits: [CREDITS.txt](CREDITS.txt).
Copyright (C) 2026 cucusawdanny. This program comes with ABSOLUTELY NO WARRANTY.

If you build on this, a credit to cucusawdanny and a link to this repository are appreciated.

This is an unofficial, free project, not affiliated with or endorsed by Facepunch or Valve.
