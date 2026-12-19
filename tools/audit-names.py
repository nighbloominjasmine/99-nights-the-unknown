#!/usr/bin/env python3
"""Checks that names written as strings in the code point at something real.

A typo in one of these doesn't fail the type check; it only shows up while
playing, as a sound that never plays or an effect that never shows:

  * Audio.play / Audio.loop / Audio.has("Name")  -> a cue in Shared/SoundCues
  * Fx.emit / Fx.emitTo / Fx.emitNear("Name")    -> a handler in FxController
  * give / count / take / has("ItemId")          -> an item in Shared/Items
  * stat = "Key" in Achievements and Missions    -> a stat some code counts
"""
import glob
import re
import sys

ROOT = __file__.rsplit("/tools/", 1)[0]


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


sources = {p: read(p) for p in glob.glob(ROOT + "/src/**/*.luau", recursive=True)}


def src(rel):
    return sources[ROOT + "/" + rel]


problems = []

# Sound cues
cues = set(re.findall(r"^\s*(\w+)\s*=\s*(?:fb\()?cue\(", src("src/shared/SoundCues.luau"), re.M))
for path, text in sources.items():
    for m in re.finditer(r'Audio\.(?:play|loop|has)\(\s*"(\w+)"', text):
        if m.group(1) not in cues:
            problems.append(f'{path}: unknown sound cue "{m.group(1)}"')

# Effects
fx = src("src/client/Controllers/FxController.luau")
handled = set(re.findall(r"^\s*(\w+)\s*=", fx, re.M))
for path, text in sources.items():
    for m in re.finditer(r'Fx\.emit(?:To|Near)?\(\s*(?:\w+,\s*)?"(\w+)"', text):
        if m.group(1) not in handled:
            problems.append(f'{path}: effect "{m.group(1)}" has no handler in FxController')

# Items
items = set(re.findall(r'\bid\s*=\s*"(\w+)"', src("src/shared/Items.luau")))
for path, text in sources.items():
    for m in re.finditer(r'(?:give|count)\(\s*(?:\w+,\s*)?"(\w+)"', text):
        if m.group(1) not in items:
            problems.append(f'{path}: unknown item "{m.group(1)}"')
    for m in re.finditer(r"(?:take|has)\(\s*\w+,\s*\{\s*(\w+)\s*=", text):
        if m.group(1) not in items:
            problems.append(f'{path}: unknown item "{m.group(1)}"')

# Stats that achievements and missions count must be counted somewhere.
counted = set()
prefixes = set()
for text in sources.values():
    counted |= set(re.findall(r'Stats\.(?:add|max)\(\s*[\w.]+,\s*"(\w+)"', text))
    counted |= set(re.findall(r'addStatRaw\(\s*\w+,\s*\w+,\s*"(\w+)"', text))
    counted |= set(re.findall(r'discover\(\s*\w+,\s*[^,]+,\s*"(\w+)"', text))
    prefixes |= set(re.findall(r'Stats\.(?:add|max)\(\s*[\w.]+,\s*"(\w+_)"\s*\.\.', text))
for rel in ("src/shared/Achievements.luau", "src/shared/Missions.luau"):
    for key in set(re.findall(r'stat\s*=\s*"(\w+)"', src(rel))):
        if key not in counted and not any(key.startswith(p) for p in prefixes):
            problems.append(f'{rel}: stat "{key}" is never counted by any code')

if problems:
    print("Name audit: FAILED")
    for p in problems:
        print("  " + p.replace(ROOT + "/", ""))
    sys.exit(1)
print(f"Name audit: {len(cues)} sound cues, {len(handled)} effects, {len(items)} items checked. PASSED")
