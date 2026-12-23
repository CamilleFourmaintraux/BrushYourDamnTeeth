# Brush Your Damn Teeth

Project Zomboid (Build 42) mods about dental hygiene, built from shared layers.
Each published mod is standalone: players enable one edition, and no code is duplicated here.
Editions, smallest first: Only Animations, Only Vanilla Items, Light, Brush Your Damn Teeth, and Experimental. Mod ids of published editions never change (`BYDT_AnimationsOnly`, `BYDT_NoNewItems`), even when their name does.

| Layer | Adds | Status |
|---|---|---|
| `1-animations` | brushing, flossing and checking animations, no gameplay (mod `BYDT_AnimationsOnly`, page Only Animations) | done |
| `2-hygiene` | hygiene, moodles, cavities (scrape, extract, on yourself or another player), infection, phantom pain, food; vanilla items only; server-authoritative (mod `BYDT_NoNewItems`, page Only Vanilla Items) | done |
| `3-light` | makeshift and homemade toothbrushes and toothpastes (crafted), Collect Fur on animals (mod `BYDT_Light`, page Light) | done |
| `4-base` | filling, mouthwash, toothpicks and the other new items (the main Brush Your Damn Teeth page) | planned |
| `experimental` | features still being tested, as an add-on to the main Brush Your Damn Teeth | planned |

## Build and test

```sh
python3 build.py             # build into dist/
luajit tests/animations.lua  # run after a build
luajit tests/hygiene.lua     # rules, server and client warnings of the Only Vanilla Items mod
luajit tests/light.lua       # item values, sandbox loading, fur and item priority of the Light mod
python3 build.py --deploy    # also copy to ~/Zomboid/Workshop to test in game
```

## How it fits together

- `editions.json`: which layers make up each mod, and which mods go on each Workshop page.
- `src/<layer>/media/`: the layers. A layer only adds files. `sandbox-options.txt` and translations are merged, and duplicates stop the build.
- `workshop/<page>/`: Workshop description and preview. `changelogs/`: one file per mod.
- Upper layers plug into lower ones through `BYDT.on(event, fn)`, the item tables in `BYDT_Core.lua` (`ITEM_PRIORITY` picks the best item carried), and in `2-hygiene` `C.extraToothbrushes` / `C.extraToothpastes` (efficiency and uses per item type) and `C.loaders` (their own sandbox options).
- `2-hygiene` keeps each character's state in player modData on the server (`lua/server/BYDT_Server.lua`). Clients report finished actions with `sendClientCommand(player, "BYDT", ...)` and get back `state`, `note` and `check`. In single player the same functions are called directly.
- `lua/shared/BYDT_Rules.lua` holds the game rules as plain functions on a data table, so they can be tested without the game.
- Translations: `src/<layer>/media/lua/shared/Translate/<LANG>/*.json`. English is the reference; a literal `%` is written `%%`.
