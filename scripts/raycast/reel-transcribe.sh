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

if ! command -v reel >/dev/null 2>&1; then
  echo "Reel is not installed. Run make install in the Reel project." >&2
  exit 1
fi

exec reel text --save
