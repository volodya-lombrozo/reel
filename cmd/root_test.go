package cmd

import (
	"bytes"
	"errors"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func TestCommands(t *testing.T) {
	for _, test := range []struct {
		name   string
		active bool
		output string
	}{
		{name: "start"},
		{name: "stop", output: "/recordings/meeting.m4a\n"},
		{name: "status", output: "idle\n"},
		{name: "status", active: true, output: "recording\n"},
	} {
		t.Run(test.name+test.output, func(t *testing.T) {
			recorder := &stubReel{active: test.active}
			root := NewRootCmd(recorder)
			var output bytes.Buffer
			root.SetOut(&output)
			root.SetArgs([]string{test.name})

			require.NoError(t, root.Execute())
			assert.Equal(t, []string{test.name}, recorder.calls)
			assert.Equal(t, test.output, output.String())
		})
	}
}

func TestCommandsRejectArguments(t *testing.T) {
	for _, name := range []string{"start", "stop", "status"} {
		t.Run(name, func(t *testing.T) {
			recorder := &stubReel{}
			root := NewRootCmd(recorder)
			root.SetArgs([]string{name, "extra"})

			require.Error(t, root.Execute())
			assert.Empty(t, recorder.calls)
		})
	}
}

func TestCommandsReturnBackendErrors(t *testing.T) {
	failure := errors.New("backend failed")
	for _, name := range []string{"start", "stop", "status"} {
		t.Run(name, func(t *testing.T) {
			root := NewRootCmd(&stubReel{err: failure})
			var output bytes.Buffer
			root.SetOut(&output)
			root.SetErr(&output)
			root.SetArgs([]string{name})

			require.ErrorIs(t, root.Execute(), failure)
			assert.Empty(t, output.String())
		})
	}
}

func TestHelpDoesNotRequireBackend(t *testing.T) {
	root := NewRootCmd(nil)
	var output bytes.Buffer
	root.SetOut(&output)
	root.SetArgs([]string{"--help"})

	require.NoError(t, root.Execute())
	for _, name := range []string{"start", "stop", "status"} {
		assert.Contains(t, output.String(), name)
	}
}

func TestPendingBackendReturnsError(t *testing.T) {
	for _, name := range []string{"start", "stop", "status"} {
		t.Run(name, func(t *testing.T) {
			root := NewRootCmd(reel.NewReal())
			root.SetArgs([]string{name})
			require.ErrorIs(t, root.Execute(), reel.ErrNotImplemented)
		})
	}
}

type stubReel struct {
	calls  []string
	active bool
	err    error
}

func (s *stubReel) Start() error {
	s.calls = append(s.calls, "start")
	return s.err
}

func (s *stubReel) Stop() (string, error) {
	s.calls = append(s.calls, "stop")
	return "/recordings/meeting.m4a", s.err
}

func (s *stubReel) Status() (bool, error) {
	s.calls = append(s.calls, "status")
	return s.active, s.err
}
