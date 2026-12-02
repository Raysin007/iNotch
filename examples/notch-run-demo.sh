#!/usr/bin/env bash
# A small demo of the notch command: push an activity, update it in a loop,
# finish it with a sound. Run it while the Notch app is open and watch the pill.
#
#   examples/notch-run-demo.sh
set -euo pipefail

if ! notch ping >/dev/null 2>&1; then
  echo "The Notch app is not running. Start it, then run this again." >&2
  exit 3
fi

# push prints the generated id so we can keep it.
ID=$(notch push "Demo task" --progress 0 --icon hammer --source demo)
echo "activity id: $ID"

for step in 1 2 3 4 5; do
  sleep 1
  percent=$((step * 20))
  notch update "$ID" --progress "$percent" --subtitle "Step $step of 5"
  echo "progress $percent%"
done

sleep 1
notch done "Demo finished" --id "$ID" --sound
echo "done. The banner shows for a few seconds, then the activity stays in the list for a minute."

# Everything the app holds right now:
notch list
