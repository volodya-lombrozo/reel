package cmd

import (
	"github.com/spf13/cobra"
	"github.com/volodya-lombrozo/reel/internal/reel"
)

func newRecordCmd() *cobra.Command {
	return &cobra.Command{
		Use:    "_record",
		Hidden: true,
		Args:   cobra.NoArgs,
		RunE:   func(cmd *cobra.Command, args []string) error { return reel.RunDaemon() },
	}
}
