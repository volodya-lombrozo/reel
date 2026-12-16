package reel

import "errors"

var ErrNotImplemented = errors.New("macOS recording backend is not implemented yet")

// Real is the integration point for the native macOS recording backend.
type Real struct{}

func NewReal() *Real {
	return &Real{}
}

func (r *Real) Start() error {
	return ErrNotImplemented
}

func (r *Real) Stop() (string, error) {
	return "", ErrNotImplemented
}

func (r *Real) Status() (bool, error) {
	return false, ErrNotImplemented
}
