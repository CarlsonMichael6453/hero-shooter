# Push Checklist — hero-shooter → GitHub Actions → GitHub Pages

Plan: Michael creates a **completely empty** repo named `hero-shooter`
(no README, no .gitignore, no license — an initial commit in the repo can
block the connector's first push). Muse pushes the project **source**
(all plain text — see the audit note below) via the GitHub connector.
The workflow in `.github/workflows/deploy.yml` then builds the Web export
on GitHub's servers and deploys it to Pages, so the 35 MB engine `.wasm`
never passes through any upload limit.

## Binary audit (done 2026-12-10)

All 19 tracked files are plain text (verified by MIME type and a NUL-byte
scan). No `.png`, `.jpg`, `.wav`, `.mp3`, `.ogg`, `.glb`, or `.res` files
exist in the project:

- **Icon:** `icon.svg` (text SVG) + `icon.svg.import` (text). Nothing to fix.
- **Sound:** all 26 sounds are synthesised at runtime in `scripts/main.gd`
  (`_make_wav` / `_tone` build `AudioStreamWAV` in code). No audio assets.
- **Models/art:** every character and the map are built from code
  (`scripts/map_builder.gd`, `scripts/character.gd`). No mesh/image assets.
- **Caches/output:** `.godot/` is gitignored; local export output lives
  outside the repo (`../hero-shooter-hosting/`, `../hero-shooter-build/`)
  and is not tracked.

## Files to push (paths relative to repo root, in this order)

1. `.github/workflows/deploy.yml`
2. `.gitignore`
3. `PUSH-CHECKLIST.md`
4. `README.md`
5. `export_presets.cfg`
6. `icon.svg`
7. `icon.svg.import`
8. `main.tscn`
9. `project.godot`
10. `scripts/bot_brain.gd`
11. `scripts/character.gd`
12. `scripts/crow.gd`
13. `scripts/decoy.gd`
14. `scripts/hero_data.gd`
15. `scripts/hud.gd`
16. `scripts/main.gd`
17. `scripts/map_builder.gd`
18. `scripts/projectile.gd`
19. `scripts/touch_controls.gd`

## Commit message

```
Hero Shooter: 4v4 third-person hero shooter (Godot 4.3) + Actions → Pages deploy
```

Target: branch `main` of `CarlsonMichael6453/hero-shooter`.

## After the push — verification

1. **Actions run starts.** Repo → Actions tab → "Deploy to GitHub Pages".
   A push made through the Muse GitHub App should trigger it. If no run
   appears within a few minutes, start it manually: Actions tab → select
   the workflow → **Run workflow** (the workflow declares
   `workflow_dispatch` for exactly this).
2. **Run goes green.** Steps: Install Godot 4.3 → Install templates →
   Import → Export Web build → Setup Pages → Upload artifact → Deploy.
   First run typically takes a few minutes (Godot + templates download).
   - If "Setup Pages" fails with a permissions/enablement error, check
     repo Settings → Pages → Source is set to **GitHub Actions** (the
     workflow requests `enablement: true`, which normally sets this).
3. **Pages URL loads:** https://carlsonmichael6453.github.io/hero-shooter/
   Expect the hero-select screen (all 8 heroes). On a phone, touch
   controls should appear automatically; on desktop, WASD/mouse.
   First load downloads the ~35 MB engine — give it a moment on Wi-Fi.
4. **If the page is a 404** right after a green run, wait 1–2 minutes —
   Pages propagation lags the deploy step.

## Known unverifiable-locally items

- The two Godot release download URLs were header-checked from the
  sandbox (HTTP 302 → release CDN, i.e. they exist) and the exact same
  binary/template set is what the local export uses, but the CI download
  itself has not been executed here.
- `actions/configure-pages` with `enablement: true` needs the repo's
  Pages feature to accept API enablement; step 2 above covers the manual
  fallback.
