.PHONY: build test test-native lint

# Override ARCH with amd64 or arm64 to build for another Mac architecture.
ARCH ?= $(shell go env GOARCH)
SWIFT_ARCH_amd64 = x86_64
SWIFT_ARCH_arm64 = arm64

build:
	mkdir -p bin
	xcrun swiftc -swift-version 5 -parse-as-library -O -target $(SWIFT_ARCH_$(ARCH))-apple-macosx15.0 -module-cache-path /tmp/reel-swift-cache -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker native/Info.plist native/Capture.swift -o bin/reel-capture
	codesign --force --sign - --identifier com.volodya-lombrozo.reel.capture bin/reel-capture
	GOOS=darwin GOARCH=$(ARCH) go build -o bin/reel .

test:
	go test ./...

lint:
	golangci-lint run

test-native:
	mkdir -p bin
	xcrun swiftc -swift-version 5 -parse-as-library -D TESTING -module-cache-path /tmp/reel-swift-cache native/Capture.swift native/AudioTest.swift -o bin/audio-test
	./bin/audio-test
