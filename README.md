# HERO SHOOTER — 4v4 Third-Person Hero Shooter (Prototype)

A from-scratch Godot 4.3 prototype: eight original heroes, one flooded opera
house, 4v4 team deathmatch (first to 25, or best score at 8:00). Bots fill
both teams — the human picks any hero, the other seven are AI-driven.
Online netcode is deliberately **not** in this build.

Art direction: **Style 1 — Polished 3D** (smooth stylised 3D, bold accent
colours, clean lighting, exaggerated silhouettes). Characters are built from
coded primitives — silhouette + accent colour + one signature prop each.

## Run it

- **Web build:** serve `~/workspace/hero-shooter-hosting/` with any static
  host and open `index.html` (single-thread template — no COOP/COEP headers
  needed).
- **Linux build:** `~/workspace/hero-shooter-build/hero-shooter.x86_64`
- **From source:** open the project in Godot 4.3, run `main.tscn`.

## Controls

WASD move · mouse aim · LMB fire · RMB aim-zoom · Space jump (flyers: ascend)
· Shift sprint · C crouch (flyers: descend) · **Q** ability 1 · **E** ability 2
· **F** ultimate · **V** melee · **1–4** Maestro's instruments · Esc releases
the mouse.

### Touch controls (phones)

Auto-detected on touch devices; can be forced with `?touch=1` in the web
URL (or `--touch` on the command line), disabled with `?touch=0`, and
cycled AUTO → ON → OFF with the **TOUCH CONTROLS** button on the hero
select screen (persisted in `user://settings.cfg`).

- **Left virtual joystick** — movement (analog, feeds the same move actions)
- **Drag anywhere on the right side** — camera look
- **Buttons** (bottom right cluster) — FIRE (large, hold), AIM (hold),
  JUMP, CROUCH, ability 1 / ability 2 (labelled with the hero's own ability
  names, dimmed on cooldown), ULT (glows gold when charged), MELEE
- **SPRINT** — toggle button above the joystick
- **Flyers** (Captain Buttons, Auntie Gravity) — JUMP/CROUCH are relabelled
  **RISE** / **SINK** and drive the same ascend/descend actions
- **Maestro** — four extra instrument buttons (VLN / CEL / BRS / TMP)
- **❚❚ pause button** (top left) — overlay with RESUME and HERO SELECT

The touch layer drives the same Input actions as keyboard/mouse via
`Input.action_press`, so gameplay code is input-agnostic. While touch mode
is on, the LMB/RMB bindings are stripped from fire/aim — otherwise the
browser's tap-to-mouse emulation would make every tap shoot. The exported
web shell also carries the anti-annoyance treatment: no tap highlight, no
text selection or long-press callout, no pinch / double-tap zoom, and no
gesture scrolling on the game page (injected via `html/head_include`).

## The match

Heroes who hit 0 HP are **downed** for 6 s: a teammate standing close revives
them (2.5 s), Saint Bernard can carry them out, enemies can finish them.
Deaths respawn at base after 4 s — unless Miss Halloway's Séance is open.

## Roster — implementation status

| Hero | Kit status |
|---|---|
| **Vesper** | FULL — chaining plasma bolts, Heat/vent, rideable damaging Tether, Superconductor + ion trail, Star in a Jar (pull + detonate), heat-speed passive |
| **Gloob** | FULL — HP-cost gobs that leave puddles, Puddleport (aim-chosen; free surfacing inside The Rewrite pool), Ink Double decoy, giant-slam during ult, ink regen/slow |
| **Miss Halloway** | FULL — Cold Spots (2 s chill → burst + slow), Pass Through (true no-collision + floor clamp, immune), Poltergeist (damage scales with nearby props, props visibly fly), Séance respawns, silent/no-shadow/no-ping passives |
| **Captain Buttons** | FULL — pellet blunderbuss with flight kickback, Shiny! (steals ult charge, refreshes Murder), 3-crow Murder, Parliament swarm zone, true flight |
| **Auntie Gravity** | FULL — scrap gun fed by battlefield junk, Updraft Gift (anyone rides), Cut the Cables (DR fall + slam), Junkyard Moon (props orbit, then burst) |
| **Maestro Ruin** | FULL — 4 instrument fire modes, Tempo aura (ally fire-rate / enemy spread), Encore (replays the last nearby ability by class: damage/move/buff), interruptible Symphony that strips shields |
| **Null** | FULL — Eraser drains cooldowns/ult charge and wipes buffs, Dead Channel (bots can't perceive him, bar hidden), Your Knife (stores a melee hit, returns it doubled), Total Blackout (enemy bots' perception/accuracy crippled; the victim team's HUD score freezes — it lies) |
| **Saint Bernard** | FULL — the Bell (melee arc + map-wide ring), Carry (downed = rescue-revive on drop; hurt living allies ride and can still shoot), Avalanche Stance (frontal DR + shelter for allies behind), Last Bell (team shields + speed), Warmth aura (allies 6 hp/s, enemies 3 hp/s) |

Simplifications vs the paper design are noted in the final build report
(tether is single-anchor, Encore replays by effect class, Blackout's HUD lie
covers the score display, carried passengers keep their own aim).

## Map — The Flooded Opera House

Stage (west, Team Dusk spawn) · flooded orchestra pit (slow water) · seat-block
cover · north/south balconies with ramps · box seats · three chandelier
platforms with permanent updraft vents · columned foyer (east, Team Dawn
spawn) with mezzanine and its own flood patch · ~46 loose props as
Poltergeist/Junkyard ammunition. Bots navigate a ~50-node waypoint graph
(A*), with flank-tagged balcony routes for Null and free flight for the
two flyers.

## Verification

Headless bot-vs-bot smoke tests (`-- --smoke`, `-- --smoke-long`):
full match simulated — 25 eliminations, 24 respawns, ults charging and
firing, zero script errors. The exported Linux binary passes the same test.
`-- --smoke --touch` additionally forces the touch layer on and confirms it
instantiates and activates with zero script errors.
