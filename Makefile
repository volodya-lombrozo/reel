.PHONY: build install test test-native lint format

ARCH ?= $(shell uname -m)
SWIFT_ARCH = $(if $(filter amd64,$(ARCH)),x86_64,$(ARCH))
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin

build:
	swift build -c release --arch $(SWIFT_ARCH)
	mkdir -p bin
	install -m 755 "$$(swift build -c release --arch $(SWIFT_ARCH) --show-bin-path)/reel" bin/reel
	codesign --force --sign - --identifier com.volodya-lombrozo.reel bin/reel

install: build
	install -d "$(DESTDIR)$(BINDIR)"
	install -m 755 bin/reel "$(DESTDIR)$(BINDIR)/reel"

test:
	swift test

test-native: test

lint:
	xcrun swift-format lint --strict --recursive Sources Tests Package.swift

format:
	xcrun swift-format format --in-place --recursive Sources Tests Package.swift
