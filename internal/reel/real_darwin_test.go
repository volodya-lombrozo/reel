package reel

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestMain(m *testing.M) {
	if os.Getenv("REEL_TEST_DAEMON") == "1" && len(os.Args) == 2 && os.Args[1] == "_record" {
		if err := RunDaemon(); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func controller(t *testing.T, helper string) *Real {
	t.Helper()
	// macOS Unix socket paths must fit in 104 bytes.
	home, err := os.MkdirTemp("/tmp", "reel-")
	require.NoError(t, err)
	t.Cleanup(func() { _ = os.RemoveAll(home) })
	t.Setenv("HOME", home)
	t.Setenv("REEL_TEST_DAEMON", "1")
	executable, err := os.Executable()
	require.NoError(t, err)
	data, err := os.ReadFile(executable)
	require.NoError(t, err)
	binary := filepath.Join(home, "reel")
	require.NoError(t, os.WriteFile(binary, data, 0700))
	require.NoError(t, os.WriteFile(filepath.Join(home, "reel-capture"), []byte(helper), 0700))
	return &Real{home: home, executable: binary}
}

func TestRecordingLifecycle(t *testing.T) {
	recorder := controller(t, `#!/bin/sh
printf '{"ready":true}\n'
read -r command
if [ "$command" = stop ]; then
  printf 'audio' > "$1"
  printf '{"path":"%s"}\n' "$1"
fi
`)
	active, err := recorder.Status()
	require.NoError(t, err)
	assert.False(t, active)
	require.NoError(t, recorder.Start())
	t.Cleanup(func() { _, _ = recorder.Stop() })
	active, err = recorder.Status()
	require.NoError(t, err)
	assert.True(t, active)
	require.ErrorContains(t, recorder.Start(), "already running")
	path, err := recorder.Stop()
	require.NoError(t, err)
	assert.True(t, strings.HasPrefix(path, filepath.Join(recorder.home, "Movies", "Reel")))
	contents, err := os.ReadFile(path)
	require.NoError(t, err)
	assert.Equal(t, "audio", string(contents))
	active, err = recorder.Status()
	require.NoError(t, err)
	assert.False(t, active)
	// Lock and socket cleanup must allow an immediate subsequent recording.
	require.NoError(t, recorder.Start())
	second, err := recorder.Stop()
	require.NoError(t, err)
	assert.NotEqual(t, path, second)
	_, err = recorder.Stop()
	require.Error(t, err)
}

func TestStartupPermissionFailure(t *testing.T) {
	recorder := controller(t, "#!/bin/sh\nprintf '{\"error\":\"microphone access denied\"}\\n'\nexit 1\n")
	require.ErrorContains(t, recorder.Start(), "microphone access denied")
	files, err := filepath.Glob(filepath.Join(recorder.home, "Movies", "Reel", "*.m4a"))
	require.NoError(t, err)
	assert.Empty(t, files)
	active, err := recorder.Status()
	require.NoError(t, err)
	assert.False(t, active)
}

func TestUnexpectedHelperExit(t *testing.T) {
	recorder := controller(t, "#!/bin/sh\nprintf '{\"ready\":true}\\n'\nread -r command\nexit 1\n")
	require.NoError(t, recorder.Start())
	_, err := recorder.Stop()
	require.ErrorContains(t, err, "stopped unexpectedly")
}

func TestStatusDoesNotHideFilesystemErrors(t *testing.T) {
	home := t.TempDir()
	require.NoError(t, os.WriteFile(filepath.Join(home, ".reel"), nil, 0600))
	_, err := (&Real{home: home}).Status()
	require.Error(t, err)
	assert.False(t, errors.Is(err, os.ErrNotExist))
}
