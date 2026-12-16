package cmd

import (
	"github.com/spf13/cobra"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func Execute() error {
	return NewRootCmd(reel.NewReal()).Execute()
}

func NewRootCmd(recorder reel.Reel) *cobra.Command {
	root := &cobra.Command{
		Use:           "reel",
		Short:         "Record system audio and microphone input on macOS",
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	root.CompletionOptions.DisableDefaultCmd = true
	root.AddCommand(newRecordCmd(), newStartCmd(recorder), newStopCmd(recorder), newStatusCmd(recorder))
	return root
}
