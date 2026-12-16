package reel

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

func connectionRefused() error { return syscall.ECONNREFUSED }

func (r *Real) Start() error {
	executable, err := os.Executable()
	if err != nil {
		return err
	}
	if r.executable != "" {
		executable = r.executable
	}
	helper := filepath.Join(filepath.Dir(executable), "reel-capture")
	if _, err = os.Stat(helper); err != nil {
		return fmt.Errorf("recording helper missing; run make build: %w", err)
	}
	directory, err := r.directory()
	if err != nil {
		return err
	}
	if err = os.MkdirAll(directory, 0700); err != nil {
		return err
	}
	log, err := os.OpenFile(filepath.Join(directory, "recorder.log"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0600)
	if err != nil {
		return err
	}
	defer func() { _ = log.Close() }()
	command := exec.Command(executable, "_record")
	command.Env = os.Environ()
	command.Stderr = log
	command.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	pipe, err := command.StdoutPipe()
	if err != nil {
		return err
	}
	if err = command.Start(); err != nil {
		return err
	}
	var result response
	err = json.NewDecoder(pipe).Decode(&result)
	_ = pipe.Close()
	if err != nil || !result.Ready {
		_ = command.Wait()
		if result.Error != "" {
			return errors.New(result.Error)
		}
		return fmt.Errorf("recorder failed to start; see %s: %v", log.Name(), err)
	}
	// The daemon closes stdout after readiness; it must survive this CLI process.
	go func() { _ = command.Wait() }()
	return nil
}

// RunDaemon is the private entry point used by reel start.
func RunDaemon() (failure error) {
	ready := false
	defer func() {
		if !ready && failure != nil {
			_ = json.NewEncoder(os.Stdout).Encode(response{Error: failure.Error()})
		}
	}()
	r := NewReal()
	directory, err := r.directory()
	if err != nil {
		return err
	}
	lock, err := os.OpenFile(filepath.Join(directory, "recording.lock"), os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		return err
	}
	defer func() { _ = lock.Close() }()
	if err = syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		return errors.New("a recording is already running or starting")
	}
	socket := filepath.Join(directory, "control.sock")
	if err = os.Remove(socket); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	executable, err := os.Executable()
	if err != nil {
		return err
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	recordings := filepath.Join(home, "Movies", "Reel")
	if err = os.MkdirAll(recordings, 0700); err != nil {
		return err
	}
	// Exclusive creation avoids replacing recordings even when timestamps coincide.
	file, err := os.CreateTemp(recordings, time.Now().Format("2006-01-02_15-04-05")+"-*.m4a")
	if err != nil {
		return err
	}
	path := file.Name()
	if err = file.Close(); err != nil {
		return err
	}
	defer func() {
		if !ready {
			_ = os.Remove(path)
		}
	}()
	helper := exec.Command(filepath.Join(filepath.Dir(executable), "reel-capture"), path)
	helper.Stderr = os.Stderr
	input, err := helper.StdinPipe()
	if err != nil {
		return err
	}
	defer func() { _ = input.Close() }()
	output, err := helper.StdoutPipe()
	if err != nil {
		return err
	}
	if err = helper.Start(); err != nil {
		return err
	}
	defer func() { _ = helper.Process.Kill(); _ = helper.Wait() }()
	decoder := json.NewDecoder(output)
	var first response
	if err = decoder.Decode(&first); err != nil {
		return fmt.Errorf("capture startup: %w", err)
	}
	if first.Error != "" {
		return errors.New(first.Error)
	}
	if !first.Ready {
		return errors.New("capture helper did not become ready")
	}
	listener, err := net.Listen("unix", socket)
	if err != nil {
		return err
	}
	defer func() { _ = listener.Close() }()
	if err = os.Chmod(socket, 0600); err != nil {
		return err
	}
	if err = json.NewEncoder(os.Stdout).Encode(response{Ready: true}); err != nil {
		return err
	}
	ready = true
	_ = os.Stdout.Close()
	completed := make(chan response, 1)
	go func() {
		var result response
		if err := decoder.Decode(&result); err != nil {
			result.Error = fmt.Sprintf("capture helper stopped unexpectedly: %v", err)
		}
		completed <- result
	}()
	connections := make(chan net.Conn)
	done := make(chan struct{})
	defer close(done)
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			select {
			case connections <- conn:
			case <-done:
				_ = conn.Close()
				return
			}
		}
	}()
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGTERM, syscall.SIGINT)
	defer signal.Stop(signals)
	for {
		select {
		case result := <-completed:
			if result.Error != "" {
				return errors.New(result.Error)
			}
			return nil
		case <-signals:
			_, _ = io.WriteString(input, "stop\n")
			select {
			case <-completed:
			case <-time.After(2 * time.Minute):
			}
			return nil
		case conn := <-connections:
			_ = conn.SetDeadline(time.Now().Add(5 * time.Minute))
			_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
			line, readerr := bufio.NewReader(conn).ReadString('\n')
			if readerr != nil {
				_ = conn.Close()
				continue
			}
			switch strings.TrimSpace(line) {
			case "status":
				_ = json.NewEncoder(conn).Encode(response{Active: true})
				_ = conn.Close()
			case "stop":
				_, err := io.WriteString(input, "stop\n")
				result := response{}
				if err != nil {
					result.Error = err.Error()
				} else {
					select {
					case result = <-completed:
					case <-time.After(4 * time.Minute):
						result.Error = "timed out finalizing recording"
					}
				}
				// Release the recording lock before stop returns so a subsequent start works.
				_ = listener.Close()
				_ = syscall.Flock(int(lock.Fd()), syscall.LOCK_UN)
				_ = json.NewEncoder(conn).Encode(result)
				_ = conn.Close()
				return nil
			default:
				_ = json.NewEncoder(conn).Encode(response{Error: "unknown recorder command"})
				_ = conn.Close()
			}
		}
	}
}
