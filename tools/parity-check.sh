#!/usr/bin/env bash
# tools/parity-check.sh: what Omarchy has that Mercury does not, for parity runs
# (docs/PARITY.md). Read-only. Compares a checkout of Omarchy with this repo:
#   binds      Omarchy's keybindings (default/hypr/bindings/*.lua) whose key combination
#              no niri bind has (niri/mercury.kdl, plus ~/.config/niri/config.kdl when it
#              exists, since Mercury keeps niri's base binds)
#   menu       Omarchy's menu labels (default/i18n/en/menu.json) with no Mercury menu row of
#              the same label (shell/Menu/menu.json)
#   templates  theme templates (default/themed/*.tpl) with no themes/templates/ counterpart
#   themes     Omarchy themes with no themes/<name>/
#   packages   Omarchy's package lists (base, x86_64-only, other) not in packages/*.txt, the
#              ones in the official repositories only (AUR and Omarchy's own repo left out)
# Differences decided on are listed in tools/parity-skips.txt ("<section> <item>  # why")
# and not reported again.
# Usage: tools/parity-check.sh [--omarchy DIR] [section...]   (DIR default: ./omarchy, or
#        $MERCURY_OMARCHY)
# Exit: 0 nothing unexplained, 1 gaps listed, 2 usage or no Omarchy checkout.
set -euo pipefail

REPO=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd)
omarchy=${MERCURY_OMARCHY:-$REPO/omarchy}
sections=()
while (($#)); do
  case "$1" in
    --omarchy) [[ $# -ge 2 ]] || { echo "--omarchy needs a directory" >&2; exit 2; }; omarchy=$2; shift 2 ;;
    binds | menu | templates | themes | packages) sections+=("$1"); shift ;;
    *) echo "Usage: tools/parity-check.sh [--omarchy DIR] [binds|menu|templates|themes|packages]..." >&2; exit 2 ;;
  esac
done
((${#sections[@]})) || sections=(binds menu templates themes packages)
[[ -d $omarchy/default ]] || { echo "No Omarchy checkout at $omarchy (pass --omarchy DIR)" >&2; exit 2; }

# The repository check for packages runs here, so the Python half stays offline and simple.
repo_pkgs=$(mktemp)
trap 'rm -f -- "$repo_pkgs"' EXIT
if [[ " ${sections[*]} " == *" packages "* ]]; then
  pacman -Slq 2>/dev/null | sort -u >"$repo_pkgs" || true
fi

python3 -I - "$REPO" "$omarchy" "${XDG_CONFIG_HOME:-$HOME/.config}/niri/config.kdl" "$repo_pkgs" "${sections[@]}" <<'PY'
import json, os, re, sys, glob

repo, omarchy, niri_user, repo_pkgs_file, *sections = sys.argv[1:]
repo_pkgs = set(open(repo_pkgs_file, encoding="utf-8").read().split())

skips = {}
skip_file = os.path.join(repo, "tools", "parity-skips.txt")
if os.path.exists(skip_file):
    for line in open(skip_file, encoding="utf-8"):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        sec, _, item = line.partition(" ")
        skips.setdefault(sec, set()).add(item.strip().lower())

def strip_jsonc(text):
    out, i, n, in_str = [], 0, len(text), False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if c == '"':
                in_str = False
            i += 1; continue
        if c == '"':
            in_str = True; out.append(c); i += 1; continue
        if text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2); i = n if j < 0 else j + 2; continue
        out.append(c); i += 1
    return re.sub(r",(\s*[}\]])", r"\1", "".join(out))

# --- binds ---------------------------------------------------------------------------------
KEYCODES = {"20": "MINUS", "21": "EQUAL", "49": "GRAVE", "34": "BRACKETLEFT", "35": "BRACKETRIGHT",
            "201": "XF86MENU", "10": "1", "11": "2", "12": "3", "13": "4", "14": "5", "15": "6",
            "16": "7", "17": "8", "18": "9", "19": "0"}
ALIASES = {"ENTER": "RETURN", "MOUSE_DOWN": "WHEELSCROLLDOWN", "MOUSE_UP": "WHEELSCROLLUP",
           "CONTROL": "CTRL", "MOD": "SUPER", "MOD4": "SUPER", "WIN": "SUPER", "ESC": "ESCAPE",
           "PRINT": "PRINT", "XF86MENU": "XF86MENU"}
MODS = ["SUPER", "CTRL", "ALT", "SHIFT"]

def norm(tokens):
    mods, key = set(), None
    for t in tokens:
        t = t.strip().upper()
        if not t:
            continue
        if t.startswith("CODE:"):
            t = KEYCODES.get(t[5:], t)
        t = ALIASES.get(t, t)
        if t in MODS:
            mods.add(t)
        else:
            key = t
    if key is None:
        return None
    return "+".join([m for m in MODS if m in mods] + [key])

def omarchy_binds():
    found = {}
    for path in sorted(glob.glob(os.path.join(omarchy, "default/hypr/bindings/*.lua"))):
        if os.path.basename(path) == "jis.lua":
            continue
        for m in re.finditer(r'o\.bind\(\s*"([^"]+)"\s*,\s*"([^"]*)"', open(path, encoding="utf-8").read()):
            combo = norm(m.group(1).split("+"))
            if combo:
                found.setdefault(combo, m.group(2))
    return found

def niri_binds():
    combos = set()
    for path in [os.path.join(repo, "niri/mercury.kdl"), niri_user]:
        if not os.path.exists(path):
            continue
        for line in open(path, encoding="utf-8"):
            line = line.strip()
            if line.startswith("//"):
                continue
            m = re.match(r'^([A-Za-z0-9_+]+)(\s|\{)', line)
            if m and "+" in m.group(1) or (m and m.group(1).upper().startswith("XF86")) or (m and m.group(1) in ("Print",)):
                combo = norm(m.group(1).split("+"))
                if combo:
                    combos.add(combo)
    return combos

def check_binds():
    have = niri_binds()
    gaps = []
    for combo, desc in sorted(omarchy_binds().items()):
        if combo in have or combo.lower() in skips.get("binds", set()):
            continue
        gaps.append(f"{combo:32} {desc}")
    return gaps

# --- menu ----------------------------------------------------------------------------------
def check_menu():
    om = json.load(open(os.path.join(omarchy, "default/i18n/en/menu.json"), encoding="utf-8"))
    me = json.loads(strip_jsonc(open(os.path.join(repo, "shell/Menu/menu.json"), encoding="utf-8").read()))
    labels = {str(v.get("label", "")).strip().lower() for v in me.values() if isinstance(v, dict)}
    gaps = []
    for key, v in sorted(om.items()):
        label = str(v.get("label", "")).strip() if isinstance(v, dict) else ""
        if not label or label.lower() in labels:
            continue
        if key.lower() in skips.get("menu", set()) or label.lower() in skips.get("menu", set()):
            continue
        gaps.append(f"{key:44} {label}")
    return gaps

# --- templates, themes ---------------------------------------------------------------------
def check_templates():
    mine = {os.path.basename(p) for p in glob.glob(os.path.join(repo, "themes/templates/*.tpl"))}
    gaps = []
    for p in sorted(glob.glob(os.path.join(omarchy, "default/themed/*.tpl"))):
        name = os.path.basename(p)
        if name in mine or name.lower() in skips.get("templates", set()):
            continue
        gaps.append(name)
    return gaps

def check_themes():
    gaps = []
    for p in sorted(glob.glob(os.path.join(omarchy, "themes/*/"))):
        name = os.path.basename(p.rstrip("/"))
        if os.path.isdir(os.path.join(repo, "themes", name)) or name.lower() in skips.get("themes", set()):
            continue
        gaps.append(name)
    return gaps

# --- packages ------------------------------------------------------------------------------
def package_names(paths):
    names = set()
    for p in paths:
        if not os.path.exists(p):
            continue
        for line in open(p, encoding="utf-8"):
            line = line.split("#", 1)[0].strip()
            if line:
                names.add(line.split()[0])
    return names

def check_packages():
    om = package_names([os.path.join(omarchy, "install", f) for f in
                        ("omarchy-base.packages", "omarchy-x86_64-only.packages", "omarchy-other.packages")])
    me = package_names(glob.glob(os.path.join(repo, "packages/*.txt")))
    gaps = []
    for name in sorted(om - me):
        if repo_pkgs and name not in repo_pkgs:
            continue
        if name.lower() in skips.get("packages", set()):
            continue
        gaps.append(name)
    return gaps

checks = {"binds": check_binds, "menu": check_menu, "templates": check_templates,
          "themes": check_themes, "packages": check_packages}
total = 0
for sec in sections:
    gaps = checks[sec]()
    total += len(gaps)
    print(f"== {sec}: {len(gaps)} not in Mercury" + ("" if gaps else " (all covered or skipped)"))
    for g in gaps:
        print("  " + g)
sys.exit(1 if total else 0)
PY
