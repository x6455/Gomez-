#!/usr/bin/env bash
set -euo pipefail

repository=/home/ubuntu/Gomez-
state_directory=/home/ubuntu/.local/state/gomez-apk-webhook
downloads_directory=/home/ubuntu/Downloads
job_state=/home/ubuntu/Gomez-/scripts/local_ci/job_state.py
job_id=${1:?Build job ID is required}
trigger_commit=${2:?Trigger commit SHA is required}
source=${3:-push}

if [[ ! "$job_id" =~ ^[[:xdigit:]]{8}$ ]]; then
  echo "Invalid build job ID: $job_id" >&2
  exit 2
fi
if [[ ! "$trigger_commit" =~ ^[[:xdigit:]]{40}$ ]]; then
  echo "Invalid trigger commit SHA: $trigger_commit" >&2
  exit 2
fi
if [[ ! "$source" =~ ^(push|manual|retry)$ ]]; then
  echo "Invalid build source: $source" >&2
  exit 2
fi

mkdir -p "$state_directory" "$downloads_directory"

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

cd "$repository"
local_head="$(git rev-parse HEAD)"
local_branch="$(git branch --show-current)"
if [[ -z "$local_branch" ]]; then
  local_branch=detached
fi
if [[ -n "$(git status --porcelain)" ]]; then
  working_tree_state="including local changes"
else
  working_tree_state="clean working tree"
fi
echo "Building VPS working tree: branch $local_branch, HEAD $local_head ($working_tree_state)"
echo "GitHub trigger commit: $trigger_commit"

set_stage "Resolving Flutter dependencies"
/home/ubuntu/flutter/bin/flutter pub get
set_stage "Building release APK"
/home/ubuntu/flutter/bin/flutter build apk --release --target-platform=android-arm64

set_stage "Validating ARM64 release APK"
apk="$repository/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$apk" ]]; then
  echo "Release APK was not created: $apk" >&2
  exit 1
fi

native_abis="$(unzip -Z1 "$apk" | awk -F/ '$1 == "lib" && NF >= 3 && $3 ~ /\.so$/ { print $2 }' | sort -u)"
if [[ "$native_abis" != "arm64-v8a" ]]; then
  echo "Expected only arm64-v8a native libraries, found: ${native_abis:-none}" >&2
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
output_size="$(stat -c '%s' "$output")"
finish_job succeeded "Build complete" "$output"
echo "Built VPS working tree at $local_head"
echo "Compressed ARM64 release APK saved to $output ($output_size bytes)"
