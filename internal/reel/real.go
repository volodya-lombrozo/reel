package reel

import (
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"time"
)

type response struct {
	Ready  bool   `json:"ready,omitempty"`
	Active bool   `json:"active,omitempty"`
	Path   string `json:"path,omitempty"`
	Error  string `json:"error,omitempty"`
}

// Real controls the background recorder through a private local socket.
type Real struct {
	home       string
	executable string
}

func NewReal() *Real { return &Real{} }

func (r *Real) directory() (string, error) {
	home := r.home
	if home == "" {
		var err error
		home, err = os.UserHomeDir()
		if err != nil {
			return "", err
		}
	}
	return filepath.Join(home, ".reel"), nil
}

func (r *Real) request(command string) (response, error) {
	directory, err := r.directory()
	if err != nil {
		return response{}, err
	}
	conn, err := net.DialTimeout("unix", filepath.Join(directory, "control.sock"), time.Second)
	if err != nil {
		return response{}, err
	}
	defer func() { _ = conn.Close() }()
	if err = conn.SetDeadline(time.Now().Add(5 * time.Minute)); err != nil {
		return response{}, err
	}
	if _, err = fmt.Fprintln(conn, command); err != nil {
		return response{}, err
	}
	var result response
	if err = json.NewDecoder(conn).Decode(&result); err != nil {
		return result, err
	}
	if result.Error != "" {
		return result, errors.New(result.Error)
	}
	return result, nil
}

func (r *Real) Stop() (string, error) {
	result, err := r.request("stop")
	if err != nil {
		return "", fmt.Errorf("stop recording: %w", err)
	}
	return result.Path, nil
}

func (r *Real) Status() (bool, error) {
	result, err := r.request("status")
	if errors.Is(err, os.ErrNotExist) || errors.Is(err, connectionRefused()) {
		return false, nil
	}
	return result.Active, err
}
