package reel

// Reel controls background recording of system audio and microphone input.
type Reel interface {
	Start() error
	Stop() (string, error)
	Status() (bool, error)
}
