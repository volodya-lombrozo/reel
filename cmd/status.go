package cmd

import (
	"fmt"

	"github.com/spf13/cobra"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func newStatusCmd(recorder reel.Reel) *cobra.Command {
	return &cobra.Command{
		Use:   "status",
		Short: "Show whether a recording is active",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			active, err := recorder.Status()
			if err != nil {
				return err
			}
			status := "idle"
			if active {
				status = "recording"
			}
			_, err = fmt.Fprintln(cmd.OutOrStdout(), status)
			return err
		},
	}
}
