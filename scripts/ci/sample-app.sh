#!/bin/bash
# Finds out what the app does when a UI test is slow or hangs.
#
#   sample-app.sh watch <folder>     every 15 seconds: one second of stack samples of the app in the simulator
#   sample-app.sh report <folder>    prints the CPU use over time, and the main thread of the busiest samples
set -uo pipefail
mode=$1
folder=$2

watch() {
  mkdir -p "$folder"
  while sleep 15; do
    pid=$(pgrep -f 'Tern\.app/Tern( |$)' | tail -1)
    [[ -n "$pid" ]] || continue
    cpu=$(ps -o %cpu= -p "$pid" | tr -d ' ')
    load=$(sysctl -n vm.loadavg | tr -d '{}')
    # `|| true`: the app can end at any time.
    # The name starts with the CPU use, so that the busiest samples are easy to find.
    name=$(printf '%04d-%s-%s' "$((10#${cpu%.*}))" "$(date -u +%H%M%S)" "$pid")
    sample "$pid" 1 -mayDie > "$folder/$name.txt" 2>&1 || true
    echo "$(date -u +%H:%M:%S) pid $pid cpu $cpu load $load" >> "$folder/timeline.log"
  done
}

report() {
  [[ -f "$folder/timeline.log" ]] || { echo "No samples."; return; }
  echo "::group::CPU use of the app"
  cat "$folder/timeline.log"
  echo "::endgroup::"
  while IFS= read -r file; do
    echo "::group::Sample $(basename "$file" .txt) (CPU, time, process)"
    if grep -q "Call graph" "$file"; then
      # The first thread is the main thread.
      awk '/Call graph/ { on = 1; next } on && /^    [0-9]+ Thread_/ && ++threads == 2 { exit } on' "$file" \
        | head -70 | cut -c1-210
    else
      head -5 "$file"
    fi
    echo "::endgroup::"
  done < <(find "$folder" -name '*.txt' | sort -r | head -6)
}

"$mode"
