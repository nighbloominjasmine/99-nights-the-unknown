#!/usr/bin/env python3
"""Static audit of the client -> server attack surface.

Fails (exit 1) unless:
  * every remote in src/shared/Remotes.luau is marked "client -> server" or
    "server -> client(s)";
  * every client -> server remote is connected on the server exactly once, and
    only through Guard.connect (which rate-limits and isolates errors);
  * no server code listens with OnServerEvent / OnServerInvoke directly
    (except Guard itself), and no RemoteFunction is used at all (a client can
    hang a server that invokes it);
  * every server -> client remote is never connected on the server.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
remotes_src = (root / "src/shared/Remotes.luau").read_text()
names = re.findall(r'^\s*"(\w+)",\s*--\s*(.*)$', remotes_src, re.M)
errors = []
c2s, s2c = set(), set()
for name, comment in names:
    if comment.startswith("client -> server"):
        c2s.add(name)
    elif comment.startswith("server -> client"):
        s2c.add(name)
    else:
        errors.append(f"{name}: comment must say 'client -> server' or 'server -> client'")

server_files = list((root / "src/server").rglob("*.luau")) + list((root / "src/lobby/server").rglob("*.luau"))
connected = {}
for f in server_files:
    # Ignore comments (Guard's own docs show an example call).
    text = "\n".join(l for l in f.read_text().splitlines() if not l.lstrip().startswith("--"))
    rel = f.relative_to(root)
    for m in re.finditer(r'Guard\.connect\("(\w+)",\s*([\d.]+)', text):
        connected.setdefault(m.group(1), []).append(f"{rel}")
    if f.name != "Guard.luau":
        for word in ("OnServerEvent", "OnServerInvoke"):
            if word in text:
                errors.append(f"{rel}: uses {word} directly; use Guard.connect")
for f in list((root / "src").rglob("*.luau")):
    if "RemoteFunction" in f.read_text():
        errors.append(f"{f.relative_to(root)}: uses a RemoteFunction")

for name in sorted(c2s):
    where = connected.get(name, [])
    if len(where) != 1:
        errors.append(f"{name}: connected {len(where)} times through Guard (want 1): {where}")
for name in sorted(s2c):
    if name in connected:
        errors.append(f"{name}: server -> client remote is listened to on the server")
for name in connected:
    if name not in c2s and name not in s2c:
        errors.append(f"{name}: Guard.connect names a remote that Remotes.luau doesn't define")

if errors:
    print("Remote audit FAILED:")
    for e in errors:
        print("  " + e)
    sys.exit(1)
print(f"Remote audit: {len(c2s)} client -> server remotes, all guarded once; {len(s2c)} server -> client. PASSED")
