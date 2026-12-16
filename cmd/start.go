package cmd

import (
	"github.com/spf13/cobra"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func newStartCmd(recorder reel.Reel) *cobra.Command {
	return &cobra.Command{
		Use:   "start",
		Short: "Start recording system audio and microphone input in the background",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			return recorder.Start()
		},
	}
}
