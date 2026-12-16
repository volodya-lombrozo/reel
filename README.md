# Reel

Reel is a macOS command-line tool for recording system audio and microphone input
into one audio file, designed to launch from Raycast.

## Usage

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
for example `2026-12-16_14-30-00-123456789.m4a`.
Both sources are mixed into one audio track. Only one recording can run at a time.

## Platform

Requires macOS 15 or later on Intel (`amd64`) or Apple Silicon (`arm64`).
Go handles the CLI; a Swift helper records audio using ScreenCaptureKit.

On first use, allow microphone and screen/system audio recording access for
your terminal or Raycast in System Settings > Privacy & Security.
No screen video is saved.

## Development

Uses [Cobra](https://github.com/spf13/cobra) for commands and
[Testify](https://github.com/stretchr/testify) for tests.
`main.go` is the entry point, `cmd/` defines commands, and `internal/reel/`
controls the background recorder. `native/` contains the Swift helper.

With Go 1.27 or later and Xcode command-line tools:

```bash
make build
make test
make test-native
```

Keep `bin/reel` and `bin/reel-capture` together and add `bin/` to your `PATH`.
Build for another Mac architecture with `make build ARCH=arm64` or `ARCH=amd64`.
Tests use a fake capture process and generated audio without recording live input.
Background errors are logged to `~/.reel/recorder.log`; temporary `.capture.mov`
files remain alongside recordings if export fails. Stopping finalizes the M4A file.

With [golangci-lint](https://golangci-lint.run/) v2.15.0 installed:

```bash
golangci-lint run
```

Lint checks also run on pushes and pull requests to `main`.
