# Reel

Reel is a macOS command-line tool for recording system audio and microphone input
into one audio file, designed to launch from Raycast.

Current version: `0.1.0-dev`.

## Installation

Requires macOS 15 or later and Swift 6.0 or later (included with Xcode).
Intel and Apple Silicon Macs are supported.

```bash
make install
```

This builds one standalone executable and installs it to `~/.local/bin/reel`.
Add that directory to your shell's `PATH` once, for example in `~/.zshrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Open a new shell to use `reel` from any directory.
Use `make install PREFIX=/another/path` to install elsewhere.
If an older Go installation exists, remove it or put `~/.local/bin` before it in `PATH`.

## Usage

```bash
reel start    # Record both audio sources in the background
reel status   # Print recording or idle
reel stop     # Stop and print the saved file path
reel last     # Copy the latest recording file to the clipboard
reel open     # Open the latest recording in the default app
reel version  # Print the current version (also: reel --version)
```

On first use, allow microphone and screen/system audio recording access in
System Settings > Privacy & Security. Permissions may be requested again after
switching from the previous Go executable. No screen video is saved.

## Recordings

Files are saved to `~/Movies/Reel/` with timestamped names,
for example `2026-12-16_14-30-00-a1b2c3d4.m4a`.
Both sources are mixed into one audio track. Only one recording can run at a time.
`last` and `open` select the most recently modified completed recording.
Empty or unfinished files are skipped. `last` copies the file itself, ready to paste.
Background errors are logged to `~/.reel/recorder.log`.
Temporary `.capture.mov` files remain alongside recordings if export fails.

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
