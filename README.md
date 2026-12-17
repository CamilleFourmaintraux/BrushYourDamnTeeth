# Brush Your Damn Teeth

Project Zomboid (Build 42) mods about dental hygiene, built from shared layers.
Each published mod is standalone: players enable one edition, and no code is duplicated here.

| Layer | Adds | Status |
|---|---|---|
| `1-animations` | brushing, flossing and checking animations, no gameplay | done |
| `2-hygiene` | dental hygiene, moodles and infection, vanilla items only | planned |
| `3-light` | toothbrush, toothpaste and dental floss variants | planned |
| `4-full` | cavities, operations, phantom pain, mouthwash, toothpicks | planned |
| `experimental` | features still being tested, as an add-on to the full edition | planned |

## Build and test

```sh
python3 build.py             # build into dist/
luajit tests/animations.lua  # run after a build
python3 build.py --deploy    # also copy to ~/Zomboid/Workshop to test in game
```

## How it fits together

- `editions.json`: which layers make up each mod, and which mods go on each Workshop page.
- `src/<layer>/media/`: the layers. A layer only adds files. `sandbox-options.txt` and translations are merged, and duplicates stop the build.
- `workshop/<page>/`: Workshop description and preview. `changelogs/`: one file per mod.
- Upper layers plug into lower ones through `BYDT.on(event, fn)` and the item tables in `BYDT_Core.lua`.
