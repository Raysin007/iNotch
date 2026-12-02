#!/usr/bin/env bash
# Example deploy script with progress in the notch.
#
# Each step updates the progress and subtitle. If any step fails, the ERR trap
# marks the activity failed with a sound. Replace the three commands with your
# own; the pattern is what matters.
#
#   examples/deploy.sh
set -euo pipefail

# If the app is not running, deploy anyway without status. A status surface
# should never block the work it reports on.
if notch ping >/dev/null 2>&1; then
  NOTCH=notch
else
  NOTCH=:
fi

ID=$($NOTCH push "Deploying site" --progress 0 --icon paperplane --source deploy)
trap '$NOTCH fail --id "$ID" --subtitle "a step failed" --sound' ERR

echo "building"
sleep 1                                   # npm run build
$NOTCH update "$ID" --progress 40 --subtitle "Built"

echo "uploading"
sleep 1                                   # rsync -a dist/ server:/var/www/site/
$NOTCH update "$ID" --progress 80 --subtitle "Uploaded"

echo "reloading"
sleep 1                                   # ssh server 'sudo systemctl reload nginx'
$NOTCH done "Site is live" --id "$ID" --sound
echo "deployed"
