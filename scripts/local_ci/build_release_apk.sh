#!/usr/bin/env bash
set -euo pipefail

repository=/home/ubuntu/Gomez-
worktree_parent=/home/ubuntu/.cache/gomez-release-worktrees
state_directory=/home/ubuntu/.local/state/gomez-apk-webhook
downloads_directory=/home/ubuntu/Downloads
job_state=/home/ubuntu/Gomez-/scripts/local_ci/job_state.py
job_id=${1:?Build job ID is required}
commit=${2:?Commit SHA is required}
source=${3:-push}

if [[ ! "$job_id" =~ ^[[:xdigit:]]{8}$ ]]; then
  echo "Invalid build job ID: $job_id" >&2
  exit 2
fi
if [[ ! "$commit" =~ ^[[:xdigit:]]{40}$ ]]; then
  echo "Invalid commit SHA: $commit" >&2
  exit 2
fi
if [[ ! "$source" =~ ^(push|manual|retry)$ ]]; then
  echo "Invalid build source: $source" >&2
  exit 2
fi

mkdir -p "$worktree_parent" "$state_directory" "$downloads_directory"

worktree=
worktree_added=false
cancel_requested=false
finished=false
current_stage=Starting

set_stage() {
  current_stage="$1"
  /usr/bin/python3 "$job_state" stage "$job_id" "$current_stage"
}

finish_job() {
  local status="$1"
  local stage="$2"
  local artifact="${3:-}"
  /usr/bin/python3 "$job_state" finish "$job_id" "$status" "$stage" "$artifact"
  finished=true
}

cleanup() {
  result=$?
  trap - EXIT
  if "$worktree_added"; then
    git -C "$repository" worktree remove --force "$worktree" || {
      echo "Failed to clean up build worktree: $worktree" >&2
    }
  fi
  if ! "$finished"; then
    if "$cancel_requested"; then
      finish_job canceled "Canceled during ${current_stage}" || true
    elif ((result != 0)); then
      finish_job failed "Failed during ${current_stage}" || true
    fi
  fi
  exit "$result"
}

on_termination() {
  cancel_requested=true
  exit 143
}

trap cleanup EXIT
trap on_termination TERM INT

set_stage "Fetching commit"
git -C "$repository" fetch --no-tags origin refs/heads/main
if ! git -C "$repository" cat-file -e "${commit}^{commit}" 2>/dev/null; then
  git -C "$repository" fetch --no-tags origin "$commit"
fi
git -C "$repository" cat-file -e "${commit}^{commit}"

last_successful_commit="$state_directory/last-successful-commit"
if [[ "$source" == "push" ]] &&
  [[ -f "$last_successful_commit" ]] &&
  [[ "$(cat "$last_successful_commit")" == "$commit" ]]; then
  finish_job skipped "Already built successfully"
  exit 0
fi

worktree="$(mktemp -d "$worktree_parent/build.XXXXXX")"
rmdir "$worktree"
git -C "$repository" worktree add --detach "$worktree" "$commit"
worktree_added=true

cd "$worktree"
set_stage "Resolving Flutter dependencies"
/home/ubuntu/flutter/bin/flutter pub get
set_stage "Building release APK"
/home/ubuntu/flutter/bin/flutter build apk --release --target-platform=android-arm64

apk="$worktree/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$apk" ]]; then
  echo "Release APK was not created: $apk" >&2
  exit 1
fi

set_stage "Saving APK to Downloads"
timestamp="$(date +'%b_%-d_%Y_%H_%M' | tr '[:upper:]' '[:lower:]')"
output="$downloads_directory/${timestamp}.apk"
suffix=2
while [[ -e "$output" ]]; do
  output="$downloads_directory/${timestamp}_${suffix}.apk"
  suffix=$((suffix + 1))
done

install -m 0644 "$apk" "$output"
finish_job succeeded "Build complete" "$output"
printf '%s\n' "$commit" >"$last_successful_commit"
echo "Built commit $commit"
echo "Release APK saved to $output"
