#!/bin/bash
# Проверка баланса ботами: каждый жук против каждого на всех аренах, без окна.
#   GODOT=/путь/к/Godot tools/qa/balance.sh [раундов=6] [o=bug:параметр:значение ...]
# Режим: MODE=pvp; свои жуки/арены: BUGS="a b" MAPS="stump".
# Пример «а что если»: tools/qa/balance.sh 6 o=rhino_beetle:mass:1.5
# Боты — tools/qa/sim.gd (жмут те же кнопки, что игроки). Хорошо: у всех жуков 40–60% побед.
cd "$(dirname "$0")/../.."
GODOT=${GODOT:-godot}
ROUNDS=${1:-6}; shift
B=${BUGS:-"rhino_beetle mantis ant firefly dragonfly ladybug stag_beetle bumblebee bombardier"}
M=${MAPS:-"leaf_pond stump picnic_plate frozen_puddle"}
MODE=${MODE:-classic}
OUT=$(mktemp)
for a in $B; do for b in $B; do [ "$a" = "$b" ] && continue; for m in $M; do echo "$a $b $m"; done; done; done | \
	xargs -P 4 -L 1 bash -c '"'"$GODOT"'" --headless --fixed-fps 60 --path . -s tools/qa/sim.gd -- bugs=$0,$1 map=$2 mode='"$MODE"' rounds='"$ROUNDS"' '"$*"' 2>&1 | grep -E "RESULT|ERROR" | sed "s/^/$0 $1 $2 /"' > "$OUT"
grep ERROR "$OUT" | sort | uniq -c | head
python3 - "$OUT" <<'PY'
import re, sys, collections
lens = []
w = collections.Counter(); g = collections.Counter(); pair = collections.defaultdict(lambda: [0, 0])
for line in open(sys.argv[1]):
    m = re.match(r'(\S+) (\S+) (\S+) RESULT (.*?) \|', line)
    if not m: continue
    a, b, _, res = m.groups()
    lm = re.search(r'len \[(.*?)\]', line)
    if lm: lens += [float(x) for x in lm.group(1).split(',') if x.strip()]
    for r in res.split():
        g[a] += 1; g[b] += 1
        if r == 'DRAW': continue
        bug = r.split('#')[0]; w[bug] += 1
        k = tuple(sorted([a, b])); pair[k][0 if bug == k[0] else 1] += 1
if lens: print(f"раундов {len(lens)}, средняя длина {sum(lens)/len(lens):.1f} с, короче 10 с: {sum(l < 10 for l in lens)}")
for k in sorted(g): print(f"{k:14s} {w[k]:4d}/{g[k]}  {round(w[k] / g[k] * 100)}%")
for k, v in sorted(pair.items()): print('  ', k[0], v[0], ':', v[1], k[1])
PY
rm -f "$OUT"
