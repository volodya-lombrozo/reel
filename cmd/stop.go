package cmd

import (
	"fmt"

	"github.com/spf13/cobra"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func newStopCmd(recorder reel.Reel) *cobra.Command {
	return &cobra.Command{
		Use:   "stop",
		Short: "Stop recording and print the saved file path",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			path, err := recorder.Stop()
			if err != nil {
				return err
			}
			_, err = fmt.Fprintln(cmd.OutOrStdout(), path)
			return err
		},
	}
}
