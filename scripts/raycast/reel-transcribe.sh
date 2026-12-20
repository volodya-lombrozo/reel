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

notify() {
  /usr/bin/osascript - "$1" "$2" <<'APPLESCRIPT' >/dev/null 2>&1 || true
on run arguments
  display notification (item 2 of arguments) with title (item 1 of arguments)
end run
APPLESCRIPT
}

if ! command -v reel >/dev/null 2>&1; then
  notify "Reel transcription failed" "Reel is not installed. Run make install in the Reel project."
  echo "Reel is not installed. Run make install in the Reel project." >&2
  exit 1
fi

# A detached worker keeps long recognition jobs independent of Raycast's script lifetime.
umask 077
mkdir -p "$HOME/.reel"
log=$(mktemp "$HOME/.reel/transcription.XXXXXX")
existing=$(reel last --text 2>/dev/null) || existing=""
if [[ -f "$existing" && -s "$existing" ]]; then
  set -- "${existing%.txt}.m4a"
else
  set --
  notify "Reel" "Transcribing the latest completed recording. You will be notified when it finishes."
fi
(
  if result=$(reel text --save "$@" 2>"$log"); then
    printf '%s\n' "$result" >>"$log"
    if [[ -f "$existing" && -s "$existing" ]]; then
      notify "Reel transcript already exists" "$(basename "$result"). Recognition skipped; its path is copied to the clipboard."
    else
      notify "Reel transcription complete" "$(basename "$result"). Transcript saved; its path is copied to the clipboard."
    fi
  else
    status=$?
    detail=$(tail -n 1 "$log")
    printf 'Reel exited with status %s\n' "$status" >>"$log"
    notify "Reel transcription failed" "${detail:-Reel exited with status $status.} See $log"
  fi
) </dev/null >/dev/null 2>&1 &
