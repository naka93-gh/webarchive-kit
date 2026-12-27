# バイナリのデフォルト配置先
BINDIR ?= $(HOME)/.local/bin

.PHONY: install build test

install: build
	mkdir -p "$(BINDIR)"
	install -m 755 "$$(swift build -c release --show-bin-path)/webarchive" "$(BINDIR)/webarchive"

build:
	swift build -c release

test:
	swift test
