# Reel

Reel is a macOS command-line tool for recording system audio and microphone input
into one audio file, designed to launch from Raycast.
It can also transcribe existing recordings into text or JSON locally with whisper.cpp or optionally with Apple Speech.

Current version: `0.1.0-dev`.

## Installation

Reel runs on macOS 15 or later. Building from source requires Swift 6.0 or later
(included with Xcode) and CMake (`brew install cmake`).
Intel and Apple Silicon Macs are supported.

```bash
make install
```

The first build downloads the pinned whisper.cpp source, verifies its SHA-256
checksum, and compiles the library into `~/.local/bin/reel`. The installed
executable runs without CMake, Xcode or a separate Whisper installation.
Speech models are downloaded separately with `reel model install`.
Add that directory to your shell's `PATH` once, for example in `~/.zshrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Open a new shell to use `reel` from any directory. For local transcription,
install the default multilingual model once with `reel model install base`.
Use `make install PREFIX=/another/path` to install elsewhere.
If an older Go installation exists, remove it or put `~/.local/bin` before it in `PATH`.

## Usage

```bash
reel start    # Record both audio sources in the background
reel status   # Print recording or idle
reel stop     # Stop and print the saved file path
reel last     # Copy the latest recording file to the clipboard
reel last --text # Print the latest recording's saved .txt transcript path (also: -t)
reel open     # Open the latest recording in the default app
reel text     # Transcribe the latest completed recording
reel model list # Show the default model and any active transcription
reel model use  # Choose an installed model as the default
reel progress # Show the active transcription or report that none is running
reel version  # Print the current version (also: reel --version)
```

On first use, allow microphone and screen/system audio recording access in
System Settings > Privacy & Security. Permissions may be requested again after
switching from the previous Go executable. No screen video is saved.

## Raycast commands

Run `make install` and `reel model install base`, then open Raycast Settings > Extensions > Script Commands
and use **Add Script Directory** to add this repository's `scripts/raycast` directory.
Keep the repository at that location so Raycast can find the scripts.

Three commands will appear:

- **Reel Start Recording** starts recording system audio and microphone input.
- **Reel Stop Recording** stops recording.
- **Reel Transcribe Recording** runs `reel text --save` on the latest completed recording,
  saves the transcript beside the audio, and copies the transcript's path to the clipboard.

All three commands use Raycast's silent mode and native HUD toasts, without
macOS notification helpers. Transcription shows a toast when processing starts,
when an existing transcript is reused, or when an immediate error occurs.
Recognition runs in the background with its progress and result logged to
`~/.reel/transcription.*`. Run the command again after processing to retrieve
the saved transcript and copy its path. A background job cannot show a later
native completion toast after its launching script has returned.
A second transcription fails immediately with an explanatory message while another
is running, including one started from the terminal.

Stop the recording before transcribing it. Transcription uses the language selection
and permissions described below; it does not identify speakers or translate languages.
You can assign hotkeys to these commands in Raycast Settings.

The scripts look for Reel in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`,
then Raycast's `PATH`. If you installed Reel elsewhere, add its directory to the
`PATH` setting in each script.

## Recordings

Files are saved to `~/Movies/Reel/` with timestamped names,
for example `2026-12-16_14-30-00-a1b2c3d4.m4a`.
Both sources are mixed into one audio track. Only one recording can run at a time.
`last` and `open` select the most recently modified completed recording.
Empty or unfinished files are skipped. `last` copies the file itself, ready to paste.
Background errors are logged to `~/.reel/recorder.log`.
Temporary `.capture.mov` files remain alongside recordings if export fails.

## Transcription

Both `reel text` and Raycast use local Whisper by default. Install Base once
with `reel model install base`. If the model is missing, Reel reports how to
install it. It only uses Apple Speech when you pass `--apple`.

```bash
reel text                                    # Latest completed recording
reel text --apple                            # Use Apple Speech explicitly
reel text --no-vad                           # Skip voice detection for quiet audio
reel text --json                             # Latest recording as JSON
reel text --save                             # Save beside the audio and copy the saved path
reel text --save --json                      # Save JSON beside the audio and copy the saved path
reel text recording.m4a                       # Dialogue-style text
reel text --json recording.m4a                # Structured JSON
reel text recording.m4a > talk.txt            # Save text to a file
reel text --json recording.m4a > talk.json     # Save JSON to a file
reel text --language ru-RU recording.m4a       # Force Russian
reel text --language en-US recording.m4a       # Force English
reel text --force recording.m4a               # Regenerate an existing transcript
```

Omitting the audio path selects the latest completed recording from `~/Movies/Reel/`,
using the same rules as `last` and `open`. Empty files and unfinished exports are skipped.

Text output lists timestamped entries with `Speaker unknown`. JSON contains
`source`, `duration` in seconds, a `dialogue` list, and segmentation metadata.
Each entry has `start`, `end`, `text`, `language`, `confidence`, and `speaker: null`.
Transcripts print to stdout by default.
Redirection saves to your chosen path, relative to the current directory.
With `--save`, Reel writes a UTF-8 transcript beside the source audio using the same
base name and a `.txt` extension (`.json` with `--json`). An existing nonempty
transcript in the requested format is reused immediately, with a message naming
the recording. This skips Speech Recognition and works while another transcription
is running. With `--save`, its path is copied again; otherwise its contents print.
Use `--force` to regenerate it, including when switching engines, models, or languages.
Reel then copies the absolute transcript path as plain text
to the clipboard and prints that path instead of the transcript.

Run `reel progress` in another terminal to see progress for a transcription
started from the CLI or Raycast. Apple Speech also shows the time range and language.
Use `reel progress --follow` (or `-f`) to print changes until the worker stops.
Ctrl+C stops the watcher and leaves the transcription running.

Progress and warnings go to stderr, leaving stdout suitable for redirection.
Apple Speech percentages count completed audio and language passes. They update
when each recognition request starts. An individual request may take up to 90 seconds.
Both engines report 100% only
after the transcript has been produced and, with `--save`, saved and copied.
Errors return a nonzero exit code without printing a partial transcript.

### Local transcription with whisper.cpp

Reel links [whisper.cpp](https://github.com/ggml-org/whisper.cpp) directly.
Download a model once, then transcribe offline without Apple Speech permission
or an API key. Only the install command downloads models.

```bash
reel model list
reel model install base             # 141 MiB, multilingual
reel model install silero           # Optional voice detection, 864 KiB
reel text --save                    # Uses Base by default
reel progress -f                    # Watch from another terminal
```

`reel model list` shows the default model and current activity above the table.
An asterisk marks the default for this shell. The running model can differ if you used `--model`. The startup
message and `reel progress` show the selected engine and whether Silero is enabled.
Reusing a saved transcript skips recognition and loads no model.

Run `reel model install` to pick a model to download. Reel lists only missing
models and saves the first verified transcription model as the default.
Installing another model leaves that choice unchanged. Silero is optional
and only detects speech, so it never counts as a transcription model.

Run `reel model use` to choose among installed transcription models.
Both commands use the same built-in terminal picker. Type to filter
(for example, `lvt` matches `large-v3-turbo`), move with Up/Down, and press
Enter to confirm. Escape or Ctrl+C cancels. Backspace
removes a character and Ctrl+U clears the filter. No external picker is needed.

With piped input or a basic terminal, Reel accepts a number or name and an
empty line cancels. Reel saves the default in
`~/.reel/default-model` for future CLI and Raycast transcriptions.

You can also set the default directly. Use `--model` for a single run and
`--force` to bypass a cached transcript when comparing models. Add `--save`
only if you want to replace the transcript on success.

```bash
reel model install large-v3-turbo   # 1.51 GiB
reel model use large-v3-turbo       # Save Turbo as the default
reel model use base                 # Switch back to Base
reel text --model large-v3-turbo --force recording.m4a
reel text --model base --language ru-RU --json recording.m4a
```

Reel verifies downloaded models against pinned SHA-256 checksums before
installing them in `~/.reel/models/`. Repeating an install verifies the existing
file. To use another local ggml model, set `REEL_WHISPER_MODEL` to its path and
run `reel text`. An explicit `--model` takes precedence over `REEL_WHISPER_MODEL`,
which overrides the saved default. Existing scripts can
continue to use `--whisper`.

Reel uses `ggml-silero-v6.2.0.bin` automatically when present to skip silence.
For quiet recordings, Reel raises the level in memory before detection and
keeps extra audio around speech boundaries. The recording stays unchanged.
Pass `--no-vad` to disable voice detection for a single run. With Silero, progress
percentages refer to detected speech. Whisper detects one language per recording
unless you specify `--language`. JSON uses Whisper segment boundaries and language
codes, with `null` for confidence.

### Apple Speech

Use `reel text --apple` to transcribe without installing a Whisper model.
Apple Speech compares Russian and English per chunk using average
word confidence. This is a heuristic, not reliable language detection within a
mixed-language sentence. Use `--language` to force a locale when needed.
Long recordings are split into chunks of at most 50 seconds. Entries follow
pauses of at least 0.8 seconds or processing boundaries, which may split words.
They are not verified speaker turns. Apple Speech does not identify speakers.

On first use, allow Reel in the macOS Speech Recognition permission prompt.
If denied, enable it in System Settings > Privacy & Security > Speech Recognition.
Apple may process the audio online. Existing files need no microphone permission.
Long recordings can encounter Apple's service rate limits.

## Development

Written in Swift using ScreenCaptureKit and Apple's
[Argument Parser](https://github.com/apple/swift-argument-parser).

```bash
make build   # Build bin/reel
make test    # CLI, background control, and generated-audio tests
make lint    # Check Swift formatting
make format  # Apply Swift formatting
```

Tests do not capture live audio. Build for another Mac architecture with
`make build ARCH=arm64` or `make build ARCH=x86_64`.
