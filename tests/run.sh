#!/usr/bin/env bash
# Run every test suite in parallel; print each summary line and the wall time.
# Exits non-zero if any suite fails, after showing that suite's output.
cd "$(dirname "$0")" || exit 2
t0=$(date +%s.%N)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

names=(test_ecomode test_max test_modes)
cmds=("python3 test_ecomode.py" "python3 test_max.py" "node test_modes.mjs")
if [ -f qml/run.sh ]; then
    names+=(qml)
    cmds+=("bash qml/run.sh")
fi

for i in "${!names[@]}"; do
    ( s=$(date +%s.%N); ${cmds[$i]} >"$out/${names[$i]}.log" 2>&1; echo $? >"$out/${names[$i]}.rc"
      echo "$(date +%s.%N) - $s" | bc >"$out/${names[$i]}.t" ) &
done
wait

strip() { sed 's/\x1b\[[0-9;]*m//g' "$1"; }
fail=0
for n in "${names[@]}"; do
    rc=$(cat "$out/$n.rc")
    summary=$(strip "$out/$n.log" | grep -E '[0-9]+ passed' | tail -1)
    printf '%-12s %6.1fs  %s\n' "$n" "$(cat "$out/$n.t")" "${summary:-(no summary line)}"
    if [ "$rc" != 0 ]; then
        fail=1
        echo "---- $n FAILED (exit $rc) ----"
        strip "$out/$n.log"
        echo "----"
    fi
done
printf 'total wall   %6.1fs\n' "$(echo "$(date +%s.%N) - $t0" | bc)"
exit $fail
