#!/usr/bin/env bash
# Builds the place and runs every check that works outside Roblox Studio.
# Needs: rojo, luau, luau-lsp on PATH, and Roblox type definitions at
# $ROBLOX_DEFS (https://github.com/JohnnyMorganz/luau-lsp/blob/main/scripts/globalTypes.d.luau).
set -euo pipefail
cd "$(dirname "$0")"
rojo sourcemap default.project.json -o sourcemap.json
rojo build default.project.json -o 99NightsTheUnknown.rbxlx
luau-lsp analyze --definitions="${ROBLOX_DEFS:?set ROBLOX_DEFS}" --sourcemap=sourcemap.json src
python3 tools/audit-remotes.py
luau tests/NightPlanner.spec.luau
luau tests/TimeUtil.spec.luau
luau tests/Inventory.spec.luau
luau tests/MonsterBrain.spec.luau
luau tests/Party.spec.luau
luau tests/Trade.spec.luau
luau tests/Progression.spec.luau
luau tests/SoundCues.spec.luau
luau tests/Shop.spec.luau
luau tests/Security.spec.luau
luau tests/Balance.spec.luau
luau tests/Bench.spec.luau
luau tests/SessionLock.spec.luau
echo "All checks passed."
