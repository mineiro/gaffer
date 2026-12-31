# gaffer — Blood 0.0.25 build and install (macOS + Linux).
#
#   make && make install-macos    macOS (LaunchAgent + ~/.local/bin + build/Gaffer.app)
#   make && make install-user     Linux user install (~/.local + systemd + D-Bus)
#   make DESTDIR=... install      Linux staged install for distro packaging

DESTDIR     ?=
PREFIX      ?= /usr/local
BINDIR      ?= $(PREFIX)/bin
DATADIR     ?= $(PREFIX)/share
UNITDIR     ?= $(PREFIX)/lib/systemd/user
DBUSDIR     ?= $(DATADIR)/dbus-1/services
APPDIR      ?= $(DATADIR)/applications
ICONDIR     ?= $(DATADIR)/icons/hicolor
VERSION     ?= 0.4.0-rc.1

BLOOD       ?= blood
ARTIFACTDIR ?= build/release
APPBUNDLE   ?= build/Gaffer.app

BINS = gafferd gaffer gaffer-tui gaffer-gui gaffer-mcp gaffer-sim

.PHONY: all build test test-drivers check lint e2e hooks install uninstall \
	install-user uninstall-user macos-app install-macos uninstall-macos clean

all: build

build:
	mkdir -p $(ARTIFACTDIR)
	$(BLOOD) build gafferd.main    -o $(ARTIFACTDIR)/gafferd
	$(BLOOD) build gaffer.cli.main -o $(ARTIFACTDIR)/gaffer
	$(BLOOD) build gaffer.tui.main -o $(ARTIFACTDIR)/gaffer-tui
	$(BLOOD) build gaffer.gui.main -o $(ARTIFACTDIR)/gaffer-gui
	$(BLOOD) build gaffer.mcp.main -o $(ARTIFACTDIR)/gaffer-mcp
	$(BLOOD) build gaffer.sim.main -o $(ARTIFACTDIR)/gaffer-sim

check:
	$(BLOOD) check

lint:
	$(BLOOD) lint

test:
	$(BLOOD) test

test-drivers:
	$(BLOOD) test packages/tools/new_driver_tests.blood packages/core/accessory_tests.blood packages/daemon/driver_tests.blood packages/daemon/*_driver_tests.blood

e2e: build
	$(BLOOD) run gaffer.tools.e2e.main -- "$(ARTIFACTDIR)"

hooks:
	git config core.hooksPath .githooks

# Staged Linux install. DESTDIR-safe: never touches live systemd, never bakes DESTDIR.
install:
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(UNITDIR) $(DESTDIR)$(DBUSDIR) $(DESTDIR)$(APPDIR)
	for bin in $(BINS); do \
		install -m 755 $(ARTIFACTDIR)/$$bin $(DESTDIR)$(BINDIR)/$$bin; \
	done
	sed 's|@BINDIR@|$(BINDIR)|g' data/gaffer.service.in \
		> $(DESTDIR)$(UNITDIR)/gaffer.service
	sed 's|@BINDIR@|$(BINDIR)|g' data/io.mineiro.gaffer.service.in \
		> $(DESTDIR)$(DBUSDIR)/io.mineiro.gaffer.service
	sed 's|@BINDIR@|$(BINDIR)|g' data/io.mineiro.gaffer.desktop.in \
		> $(DESTDIR)$(APPDIR)/io.mineiro.gaffer.desktop
	@if [ -d assets/icon/linux ]; then \
		for sz in 16 32 64 128 256 512; do \
			if [ -f assets/icon/linux/gaffer_$${sz}.png ]; then \
				install -d $(DESTDIR)$(ICONDIR)/$${sz}x$${sz}/apps; \
				install -m 644 assets/icon/linux/gaffer_$${sz}.png $(DESTDIR)$(ICONDIR)/$${sz}x$${sz}/apps/gaffer.png; \
			fi; \
		done; \
	fi

uninstall:
	for bin in $(BINS); do rm -f $(DESTDIR)$(BINDIR)/$$bin; done
	rm -f $(DESTDIR)$(UNITDIR)/gaffer.service
	rm -f $(DESTDIR)$(DBUSDIR)/io.mineiro.gaffer.service
	rm -f $(DESTDIR)$(APPDIR)/io.mineiro.gaffer.desktop
	for sz in 16 32 64 128 256 512; do \
		rm -f $(DESTDIR)$(ICONDIR)/$${sz}x$${sz}/apps/gaffer.png; \
	done

# Convenience Linux user install.
install-user: PREFIX  = $(HOME)/.local
install-user: UNITDIR = $(HOME)/.config/systemd/user
install-user: build install
	systemctl --user daemon-reload
	@echo "installed. Start with: systemctl --user enable --now gaffer.service"

uninstall-user: PREFIX  = $(HOME)/.local
uninstall-user: UNITDIR = $(HOME)/.config/systemd/user
uninstall-user:
	-systemctl --user disable --now gaffer.service
	$(MAKE) PREFIX=$(HOME)/.local UNITDIR=$(HOME)/.config/systemd/user uninstall
	systemctl --user daemon-reload

# macOS Gaffer.app bundle with 3D rendered Gaffer.icns and license notices.
macos-app:
	scripts/app.sh

# macOS user install: binaries in ~/.local/bin, LaunchAgent, and Gaffer.app bundle.
install-macos: PREFIX = $(HOME)/.local
install-macos: build macos-app
	install -d $(PREFIX)/bin $(HOME)/Library/LaunchAgents $(HOME)/Library/Logs/gaffer
	for bin in $(BINS); do \
		install -m 755 $(ARTIFACTDIR)/$$bin $(PREFIX)/bin/$$bin; \
	done
	sed -e 's|@BINDIR@|$(PREFIX)/bin|g' -e 's|@LOGDIR@|$(HOME)/Library/Logs/gaffer|g' \
		data/io.mineiro.gaffer.plist.in > $(HOME)/Library/LaunchAgents/io.mineiro.gaffer.plist
	-launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.mineiro.gaffer.plist 2>/dev/null || true
	launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.mineiro.gaffer.plist
	@echo "installed macOS binaries + LaunchAgent + $(APPBUNDLE)."

uninstall-macos: PREFIX = $(HOME)/.local
uninstall-macos:
	-launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.mineiro.gaffer.plist 2>/dev/null || true
	rm -f $(HOME)/Library/LaunchAgents/io.mineiro.gaffer.plist
	for bin in $(BINS); do rm -f $(PREFIX)/bin/$$bin; done

clean:
	rm -rf build vendor result
