# Reel

Reel is a macOS command-line tool for recording system audio and microphone input
into one audio file, designed to launch from Raycast.

## Planned Usage

Start recording both audio sources in the background:

```bash
reel start
```

Stop recording and print the saved file path:

```bash
reel stop
```

Check whether a recording is active:

```bash
reel status
```

## Recordings

Files are saved to `~/Movies/Reel/` with timestamped names,
for example `2026-12-16_14-30-00.m4a`.

## Platform

Targets Intel (`amd64`) and Apple Silicon (`arm64`) Macs.
The CLI uses Go; recording requires native macOS APIs through a Swift helper
or an Objective-C bridge. The minimum macOS version is to be determined.
