#!/usr/bin/env bash
set -euo pipefail

repository=/home/ubuntu/Gomez-
worktree_parent=/home/ubuntu/.cache/gomez-release-worktrees
state_directory=/home/ubuntu/.local/state/gomez-apk-webhook
downloads_directory=/home/ubuntu/Downloads
notifier=/home/ubuntu/Gomez-/scripts/local_ci/telegram_notifier.py

mkdir -p "$worktree_parent" "$state_directory" "$downloads_directory"

build_id="$(date -u +'%Y%m%dT%H%M%SZ')-$$"
started_at="$(date +%s)"
commit=pending
current_stage=queued
artifact=
telegram_state_log="${GOMEZ_BUILD_LOG_PATH:-${state_directory}/build-${build_id}.log}"
notify_telegram() {
  if ! /usr/bin/python3 "$notifier" "$1" "$commit" "$started_at" \
    "$build_id" "$artifact" "$telegram_state_log"; then
    echo "Telegram update failed for stage: $1" >&2
  fi
}

worktree=
worktree_added=false
cleanup() {
  result=$?
  if ((result != 0)); then
    notify_telegram failed
  fi
  if "$worktree_added"; then
    git -C "$repository" worktree remove --force "$worktree" || {
      echo "Failed to clean up build worktree: $worktree" >&2
    }
  fi
  exit "$result"
}
trap cleanup EXIT

notify_telegram "$current_stage"
exec 9>"$state_directory/build.lock"
flock 9

current_stage=fetching
notify_telegram "$current_stage"
git -C "$repository" fetch --no-tags origin refs/heads/main
commit="$(git -C "$repository" rev-parse FETCH_HEAD)"
last_successful_commit="$state_directory/last-successful-commit"
if [[ -f "$last_successful_commit" ]] &&
  [[ "$(cat "$last_successful_commit")" == "$commit" ]]; then
  echo "Commit $commit has already been built successfully."
  notify_telegram skipped
  exit 0
fi

worktree="$(mktemp -d "$worktree_parent/build.XXXXXX")"
rmdir "$worktree"
git -C "$repository" worktree add --detach "$worktree" "$commit"
worktree_added=true

cd "$worktree"
current_stage=resolving
notify_telegram "$current_stage"
/home/ubuntu/flutter/bin/flutter pub get
current_stage=building
notify_telegram "$current_stage"
/home/ubuntu/flutter/bin/flutter build apk --release

apk="$worktree/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$apk" ]]; then
  echo "Release APK was not created: $apk" >&2
  exit 1
fi

current_stage=packaging
notify_telegram "$current_stage"
timestamp="$(date +'%b_%-d_%Y_%H_%M' | tr '[:upper:]' '[:lower:]')"
output="$downloads_directory/${timestamp}.apk"
suffix=2
while [[ -e "$output" ]]; do
  output="$downloads_directory/${timestamp}_${suffix}.apk"
  suffix=$((suffix + 1))
done

install -m 0644 "$apk" "$output"
printf '%s\n' "$commit" >"$last_successful_commit"
artifact="$output"
notify_telegram success
echo "Built commit $commit"
echo "Release APK saved to $output"
