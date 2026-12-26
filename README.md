# Brush Your Damn Teeth

Project Zomboid (Build 42) mods about dental hygiene, built from shared layers.
Each published mod is standalone: players enable one edition, and no code is duplicated here.
Editions, smallest first: Only Animations, Only Vanilla Items, Light, Brush Your Damn Teeth, and Experimental. Mod ids of published editions never change (`BYDT_AnimationsOnly`, `BYDT_NoNewItems`, `BrushYourDamnTeeth`, `BrushYourDamnTeethExperimental`), even when their name does.

| Layer | Adds | Status |
|---|---|---|
| `1-animations` | brushing, flossing and checking animations, no gameplay (mod `BYDT_AnimationsOnly`, page Only Animations) | done |
| `2-hygiene` | hygiene, moodles, cavities (scrape, extract, on yourself or another player), infection, phantom pain, food; vanilla items only; server-authoritative (mod `BYDT_NoNewItems`, page Only Vanilla Items) | done |
| `3-light` | makeshift and homemade toothbrushes and toothpastes (crafted), Collect Fur on animals (mod `BYDT_Light`, page Light) | done |
| `4-base` | everything of 1.x: charcoal toothpaste, crafted floss, toothpicks, mouthwash (hygiene and infection), filling a cavity, coconut oil; reads 1.x saves (mod `BrushYourDamnTeeth`, the main page 3794105078) | done |
| `5-experimental` | eating gets slower the more teeth are missing (mod `BrushYourDamnTeethExperimental`, same page) | done |
| `traits` | addon, its own page: dental traits (Good/Bad Brusher, Few Teeth Left, Strong Teeth, Weak Enamel, Sweet Tooth, Teeth Grinder, Meticulous and Negligent Flosser, Dentophobia), the Dentist profession (no trait of its own, like vanilla), Smoker and Brawler effects, all set on its sandbox page (costs through a Lua `getCost` patch); works with any edition but Only Animations by wrapping the public `R`/`S`/`Ops` functions (mod `BYDT_Traits`) | experimental, ready to publish |

## Build and test

```sh
python3 build.py             # build into dist/
luajit tests/animations.lua  # run after a build
luajit tests/hygiene.lua     # rules, server and client warnings of the Only Vanilla Items mod
luajit tests/light.lua       # item values, sandbox loading, fur and item priority of the Light mod
luajit tests/base.lua        # 1.x saves, toothpicks, floss, mouthwash, charcoal paste and filling of the main mod
luajit tests/experimental.lua # chewing slowdown and soft food only of the Experimental mod
luajit tests/traits.lua      # the traits addon, on Only Vanilla Items
python3 build.py --deploy    # also copy to ~/Zomboid/Workshop to test in game
```

## How it fits together

- `editions.json`: which layers make up each mod, and which mods go on each Workshop page.
- `src/<layer>/media/`: the layers. A layer only adds files. `sandbox-options.txt` and translations are merged, and duplicates stop the build.
- `workshop/<page>/`: Workshop description and preview. `changelogs/`: one file per mod.
- The Workshop id, tags, visibility, title, description and preview may be changed in the game before publishing. The build takes them back from `~/Zomboid/Workshop/<page>` into `workshop/<page>/`. `.deployed/` (not in git) keeps what the last deploy wrote: a title, description or preview changed both in the game and in the repo stops the build.
- Upper layers plug into lower ones through `BYDT.on(event, fn)`, the item tables in `BYDT_Core.lua` (`ITEM_PRIORITY` picks the best item carried), and in `2-hygiene` `C.extraToothbrushes` / `C.extraToothpastes` (efficiency and uses per item type) and `C.loaders` (their own sandbox options).
- `2-hygiene` keeps each character's state in player modData on the server (`lua/server/BYDT_Server.lua`). Clients report finished actions with `sendClientCommand(player, "BYDT", ...)` and get back `state`, `note` and `check`. In single player the same functions are called directly.
- `lua/shared/BYDT_Rules.lua` holds the game rules as plain functions on a data table, so they can be tested without the game.
- `sandbox-options.txt`: a line `@after BYDT.Name` before an option places it after that lower-layer option; a line `@replace` replaces the lower-layer option of the same name in place (4-base: `OpDisinfection` with 1.x's five choices, texts in `Sandbox.override.json`).
- Translations: `src/<layer>/media/lua/shared/Translate/<LANG>/*.json`. English is the reference; a literal `%` is written `%%`. A `<File>.override.json` replaces texts of a lower layer that don't fit the edition (4-base: cavity and infection moodles that now mention filling and mouthwash).
- `4-base` plugs into `2-hygiene` through `C.extraFloss`, `R.OPS` / `Ops.ORDER` / `Ops.LABELS` (a new operation), `S.OP_EXTRA` / `Ops.EXTRA_BLOCK` (an operation needing more than its tool), `S.LIQUID_ITEMS` / `Ops.LIQUID_ITEMS` (drainable antiseptics), `S.STATE_FIELDS`, `S.ADVICE`, `S.COMMANDS`, and wraps `R.migrate`, `R.healCap`, `R.checkAdvice`, `S.brush` and `S.debug`.
- Saves from 1.x: same mod ids and modData key. `R.migrate` turns the old drain (`floors`) into `ceilings` and drops obsolete fields; `BYDT_SavesFrom1x.txt` keeps 1.x's item maximums (makeshift 30 / homemade 40 toothbrush condition, floss 1000 doses). Script files load in file-name order, so it must sort after `BYDT_LightItems.txt`.
