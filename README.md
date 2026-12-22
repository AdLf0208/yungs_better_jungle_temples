# YUNG's Better Jungle Temples — Horizon port

The worldgen data of **YUNG's Better Jungle Temples 3.1.2** (NeoForge, Minecraft
1.21.1) as a Horizon **content mod** (`.hmod`, API 0.2) for Minecraft **26.3**:
one structure, 127 templates, 17 template pools, 2 processor lists, its loot
tables and tags. No code — the Java mod's placement and processors are expressed
with the game's own data processors.

- **Licence:** LGPL-3.0 (the upstream mod's). `LICENSE` is the upstream text,
  `LICENSE-NOTICE.md` records where it was read.
- **Package:** `content/betterjungletemples.hmod`, 632,952 B, sha256
  `353285235c99627ced9a5838507690e5d99a209de7546259bf36811a41a1d149`, 158
  entries, version **0.2.2**, reproducible (two clean builds hash identically).
- **Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, horizon-mixins
  `e59da9094f0c2fdda6c627fe9eff22dec6a906f0` (campaign pin; the package itself is
  content-only and names no native pin).

## What this slice does

- The structure `betterjungletemples:jungle_temple` places and generates: a
  YUNG's jigsaw whose start is 25–30 blocks under the surface, its 17 pools and
  127 templates assembled by the game, its chests filled from
  `betterjungletemples:chests/{campsite,treasure}`, its biome tag attached to
  `#minecraft:has_structure/jungle_temple`. A **world-generated** temple is
  entered on foot (`ctl goto` in 64-block stages, so its chunks stay loaded),
  censused (its markers present, no template placeholder) and its treasure chest
  opened (hosted run 50996963145).
- Its placement is carried as `minecraft:random_spread` with YUNG's own rules
  (`horizon:avoid_biomes` for the ocean/river refusal,
  `horizon:exclusion_zone` for the enhanced exclusion zone around
  `minecraft:jungle_temples`).
- Its processor lists are carried: the palette-replacement, pillar, torch,
  blast-furnace and cave-vine processors are `horizon:pick` /
  `horizon:yung_pillar` with the mod's own probabilities and properties. Since
  0.2.1 the cave vines carry YUNG's uniform age and 25 % berries; since 0.2.2 the
  four flagged stair outputs re-roll their facing/half.
- The carried `archaeology/emerald` table is proved end to end: the placed
  challenge room's `suspicious_gravel` names it and brushing yields exactly one
  emerald (a bare suspicious gravel brushed the same way yields none).
- Both carried chest tables are proved by name: 38 chests placed with
  `betterjungletemples:chests/{campsite,treasure}` and a fixed seed, every
  rolled item checked against that table's own JSON with the whole declared
  pool seen, and a chest with no loot table yields only its seeded stick.
- The five pool elements gated on Create/Supplementaries/Alex's Mobs are off
  (their templates stay in the package unused), so no placed template names
  another mod's blocks.

## What it does not do (see `notes.md`)

- Dispensers in the temple are empty (the mod filled them with random arrows);
  the temple's item frames are template entities and do place.
- Placed water does not flow.
- Vanilla `minecraft:jungle_pyramid`s still generate (the mod's mixin turned
  them off; there is no `horizon:disables` at this pin).
- The mod's `yungsapi` tag file is not shipped (a content mod may only own its
  own namespace), so two YUNG content ports cannot be enabled together.

## Building and checking

The campaign's slices run on the hosted GitHub Actions pipeline
(`ports/tools/gh-slice.sh` on `test/github-actions-<mod>`); the local commands
below are the maintainer's fallback:

```sh
python3 tools/build_content.py                 # content/ from the jar + the pinned carry
cd content && cargo horizon-mod build          # target/horizon-mod/betterjungletemples.hmod
cargo horizon-mod check betterjungletemples.hmod
```

The in-game check, `tools/e2e.sh`, runs one leg per launch (`MODE=place`,
`MODE=vanilla`, `MODE=absent`, `MODE=reroll`, `SELFTEST=1`); `VALIDATION.md` and
`notes.md` carry the recorded output.
