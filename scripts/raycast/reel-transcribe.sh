#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Reel Transcribe Recording
# @raycast.mode silent

# Optional parameters:
# @raycast.packageName Reel
# @raycast.description Save the latest recording's transcript beside the audio and copy its path.

set -euo pipefail

# Raycast does not load your interactive shell configuration.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

# In silent mode Raycast displays the last output line as its native HUD toast.
if ! command -v reel >/dev/null 2>&1; then
  echo "Reel is not installed. Run make install in the Reel project."
  exit 1
fi

umask 077
mkdir -p "$HOME/.reel"
log=$(mktemp "$HOME/.reel/transcription.XXXXXX")
existing=$(reel last --text 2>/dev/null) || existing=""
if [[ -f "$existing" && -s "$existing" ]]; then
  if result=$(reel text --save "${existing%.txt}.m4a" 2>"$log"); then
    printf '%s\n' "$result" >>"$log"
    echo "Transcript already exists: $(basename "$result"). Path copied to clipboard."
  else
    status=$?
    echo "$(tail -n 1 "$log") See $log"
    exit "$status"
  fi
  exit 0
fi

# Keep recognition independent of Raycast's script lifetime; never stream progress
# to Raycast. Wait only for Reel's startup acknowledgement or an immediate error.
(
  if result=$(reel text --save 2>"$log"); then
    printf '%s\n' "$result" >>"$log"
  else
    status=$?
    printf 'Reel exited with status %s\n' "$status" >>"$log"
    exit "$status"
  fi
) </dev/null >/dev/null 2>&1 &
worker=$!
for ((attempt=0; attempt<60; attempt++)); do
  if ! kill -0 "$worker" 2>/dev/null; then
    if wait "$worker"; then
      echo "Transcript ready: $(basename "$(tail -n 1 "$log")"). Path copied to clipboard."
    else
      status=$?
      echo "Transcription failed: $(head -n 1 "$log") See $log"
      exit "$status"
    fi
    exit 0
  fi
  first=$(head -n 1 "$log")
  case "$first" in
    Transcribing*)
      echo "$first Run this command again when ready to retrieve the transcript."
      exit 0
      ;;
    Error:*)
      echo "$first See $log"
      exit 1
      ;;
  esac
  sleep 0.05
done
echo "Transcription is starting. Details: $log"
