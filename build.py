#!/usr/bin/env python3
"""Assemble the standalone mods from the layers in src/.

  python3 build.py            build every Workshop page into dist/
  python3 build.py --deploy   also copy them to ~/Zomboid/Workshop for in-game testing

A layer may only ADD to the ones below it. Two layers providing the same file,
sandbox option or translation key is an error. Only sandbox-options.txt and the
Translate/*.json files are merged; a Translate/<File>.override.json replaces texts
a lower layer wrote (in the same language) that no longer fit the edition.
In sandbox-options.txt, a line "@after BYDT.Name" before an option places it right
after that option of a lower layer (the sandbox menu keeps the file's order), and a
line "@replace" before an option replaces the lower layer's option of that name, in
place (its texts then come from Sandbox.override.json).
"""
import argparse
import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DIST = ROOT / "dist"
WORKSHOP = Path.home() / "Zomboid" / "Workshop"


class BuildError(Exception):
    pass


def merge_layers(mod_id, layers, media):
    """Write the merged layers into `media`."""
    owners, translations, options = {}, {}, []
    option_owner = {}
    for layer in layers:
        src = ROOT / "src" / layer / "media"
        if not src.is_dir():
            raise BuildError(f"{mod_id}: missing layer {src}")
        for file in sorted(p for p in src.rglob("*") if p.is_file()):
            rel = file.relative_to(src)
            if rel.as_posix() == "sandbox-options.txt":
                text = re.sub(r"^\s*VERSION\s*=\s*1\s*,", "", file.read_text("utf-8"))
                blocks = re.findall(r"((?:^[ \t]*@(?:after[ \t]+\S+|replace)[ \t]*\n)?^[ \t]*option\s+\S+\s*\{.*?^\}[ \t]*$)",
                                    text, re.M | re.S)
                rest = text
                for block in blocks:
                    rest = rest.replace(block, "", 1)
                if rest.strip():
                    raise BuildError(f"{mod_id}: {layer}/sandbox-options.txt has text outside options: {rest.strip()[:60]}")
                for block in blocks:
                    after = re.match(r"^[ \t]*@after[ \t]+(\S+)[ \t]*\n", block)
                    if after:
                        block = block[after.end():]
                    replace = re.match(r"^[ \t]*@replace[ \t]*\n", block)
                    if replace:
                        block = block[replace.end():]
                    name = re.search(r"option\s+(\S+)", block).group(1)
                    if replace:
                        names = [re.search(r"option\s+(\S+)", b).group(1) for b in options]
                        if name not in names:
                            raise BuildError(f"{mod_id}: {layer} replaces {name}, which no lower layer has")
                        options[names.index(name)] = block.strip()
                        option_owner[name] = layer
                        continue
                    if name in option_owner:
                        raise BuildError(f"{mod_id}: option {name} in both {option_owner[name]} and {layer}")
                    option_owner[name] = layer
                    if after:
                        names = [re.search(r"option\s+(\S+)", b).group(1) for b in options]
                        if after.group(1) not in names:
                            raise BuildError(f"{mod_id}: {name} placed after unknown option {after.group(1)}")
                        options.insert(names.index(after.group(1)) + 1, block.strip())
                    else:
                        options.append(block.strip())
            elif "Translate" in rel.parts and file.name.endswith(".override.json"):
                # Texts a lower layer wrote that no longer fit this edition (UI.override.json).
                target = rel.with_name(file.name.replace(".override.json", ".json"))
                merged = translations.setdefault(target, {})
                for key, value in json.loads(file.read_text("utf-8")).items():
                    if key not in merged:
                        raise BuildError(f"{mod_id}: {layer}/{rel} overrides {key}, which no lower layer has")
                    merged[key] = value
            elif "Translate" in rel.parts and rel.suffix == ".json":
                merged = translations.setdefault(rel, {})
                for key, value in json.loads(file.read_text("utf-8")).items():
                    if key in merged:
                        raise BuildError(f"{mod_id}: translation {key} duplicated in {layer}/{rel}")
                    merged[key] = value
            else:
                if rel in owners:
                    raise BuildError(f"{mod_id}: {rel} in both {owners[rel]} and {layer}")
                owners[rel] = layer
                (media / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(file, media / rel)

    for rel, merged in translations.items():
        (media / rel).parent.mkdir(parents=True, exist_ok=True)
        (media / rel).write_text(json.dumps(merged, ensure_ascii=False, indent=2) + "\n", "utf-8")
    if options:
        (media / "sandbox-options.txt").write_text("VERSION = 1,\n\n" + "\n\n".join(options) + "\n", "utf-8")
        check_option_texts(mod_id, "\n".join(options), translations)


def check_option_texts(mod_id, options, translations):
    english = {}
    for rel, merged in translations.items():
        if "EN" in rel.parts:
            english.update(merged)
    for key in set(re.findall(r"\b(?:translation|page)\s*=\s*(\w+)", options)):
        if f"Sandbox_{key}" not in english:
            raise BuildError(f"{mod_id}: no English text for Sandbox_{key}")


def mod_info(mod_id, mod):
    lines = [f"name={mod['name']}", f"id={mod_id}", f"description={mod['description']}",
             "author=Cam3", "versionMin=42.0", f"modversion={mod['version']}"]
    for field in ("require", "incompatible"):
        if mod[field]:
            lines.append(f"{field}=" + ",".join("\\" + i for i in mod[field]))
    lines += ["poster=poster.png", "icon=poster.png"]
    return "\n".join(lines) + "\n"


def build_mod(mod_id, mod, out, page):
    merge_layers(mod_id, mod["layers"], out / "42" / "media")
    for folder in (out, out / "42"):
        (folder / "mod.info").write_text(mod_info(mod_id, mod), "utf-8")
        shutil.copyfile(ROOT / "workshop" / page / "preview.png", folder / "poster.png")
    (out / "common").mkdir()
    changelog = (ROOT / "changelogs" / f"{mod_id}.txt").read_text("utf-8")
    if f"v{mod['version']} ]" not in changelog:
        raise BuildError(f"{mod_id}: no changelog entry for v{mod['version']}")
    (out / "common" / "ChangeLog.txt").write_text(changelog, "utf-8")


def keep_workshop_id(page):
    """The game writes the Workshop id into the deployed workshop.txt: bring it back to the repo."""
    deployed, source = WORKSHOP / page / "workshop.txt", ROOT / "workshop" / page / "workshop.txt"
    if not deployed.is_file():
        return
    pattern = re.compile(r"^id=(\d+)\s*$", re.M)
    live, text = pattern.search(deployed.read_text("utf-8")), source.read_text("utf-8")
    known = pattern.search(text)
    if live and not known:
        source.write_text(text.replace("version=1\n", f"version=1\nid={live[1]}\n", 1), "utf-8")
        print(f"saved Workshop id {live[1]} to {source.relative_to(ROOT)}")
    elif live and known and live[1] != known[1]:
        raise BuildError(f"{page}: Workshop id {live[1]} in {deployed} but {known[1]} in the repo")
    # Tags and visibility are chosen in the game's upload screen, which saves them to the deployed
    # workshop.txt: keep the user's choice instead of overwriting it with the repo's.
    text = source.read_text("utf-8")
    for field in ("tags", "visibility"):
        line = re.compile(rf"^{field}=.*$", re.M)
        chosen, ours = line.search(deployed.read_text("utf-8")), line.search(text)
        if chosen and ours and chosen[0] != ours[0]:
            text = text.replace(ours[0], chosen[0], 1)
            print(f"kept {chosen[0]} from the deployed {page}/workshop.txt")
    source.write_text(text, "utf-8")


def main():
    parser = argparse.ArgumentParser(description="Build the Brush Your Damn Teeth mods.")
    parser.add_argument("--deploy", action="store_true", help="copy the result to ~/Zomboid/Workshop")
    args = parser.parse_args()

    config = json.loads((ROOT / "editions.json").read_text("utf-8"))
    shutil.rmtree(DIST, ignore_errors=True)
    for page, mod_ids in config["pages"].items():
        keep_workshop_id(page)
        shutil.copytree(ROOT / "workshop" / page, DIST / page)
        for mod_id in mod_ids:
            build_mod(mod_id, config["mods"][mod_id], DIST / page / "Contents" / "mods" / mod_id, page)
        print(f"built {page}: {', '.join(mod_ids)}")

    if args.deploy:
        WORKSHOP.mkdir(parents=True, exist_ok=True)
        for page in config["pages"]:
            target = WORKSHOP / page
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(DIST / page, target)
            print(f"deployed to {target}")


if __name__ == "__main__":
    try:
        main()
    except BuildError as error:
        sys.exit(f"error: {error}")
