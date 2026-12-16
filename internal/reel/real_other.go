//go:build !darwin

package reel

import (
	"errors"
	"syscall"
)

func connectionRefused() error { return syscall.ECONNREFUSED }
func (r *Real) Start() error   { return errors.New("recording requires macOS 15 or later") }
func RunDaemon() error         { return errors.New("recording requires macOS 15 or later") }
