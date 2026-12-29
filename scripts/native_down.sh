#!/usr/bin/env bash
# Stops only the processes native_up.sh started. Data stays in run/.
set -uo pipefail
cd "$(dirname "$0")/.."
shopt -s nullglob
pids=()
for f in run/pids/*; do
  pid=$(cat "$f")
  # After a reboot the number may belong to another program, so check that the
  # process still runs from this folder before signalling it.
  if [[ "$(readlink "/proc/$pid/cwd" 2>/dev/null)" == "$PWD" ]]; then
    kill -TERM -- "-$pid" 2>/dev/null && pids+=("$pid")
  fi
  rm -f "$f"
done
for _ in $(seq 1 15); do
  alive=0
  for pid in "${pids[@]}"; do kill -0 -- "-$pid" 2>/dev/null && alive=1; done
  [[ $alive == 0 ]] && break
  sleep 1
done
for pid in "${pids[@]}"; do kill -KILL -- "-$pid" 2>/dev/null; done
echo "Stopped ${#pids[@]} processes"
