APP     := build/servicebar.app
DEST    := $(HOME)/Applications/servicebar.app
LABEL   := com.servicebar.app
AGENT   := $(HOME)/Library/LaunchAgents/$(LABEL).plist
CONFIG  := $(HOME)/.config/servicebar/services.json
DOMAIN  := gui/$(shell id -u)
SOURCES := $(wildcard Sources/*.swift)

.PHONY: build test install agent-install agent-uninstall clean

build: $(APP)

$(APP): $(SOURCES) Info.plist
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/Info.plist
	swiftc -O -o $(APP)/Contents/MacOS/servicebar $(SOURCES)

test:
	mkdir -p build
	swiftc -o build/tests Sources/Services.swift Tests/main.swift
	build/tests

# Copies the app to ~/Applications and the example config if there is none yet.
install: build
	mkdir -p $(HOME)/Applications $(dir $(CONFIG))
	rm -rf $(DEST)
	cp -R $(APP) $(DEST)
	[ -f $(CONFIG) ] || cp services.example.json $(CONFIG)

agent-install: install
	sed -e 's|@APP@|$(DEST)|' -e 's|@HOME@|$(HOME)|' com.servicebar.app.plist.in > $(AGENT)
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	launchctl bootstrap $(DOMAIN) $(AGENT)

agent-uninstall:
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	rm -f $(AGENT)

clean:
	rm -rf build
