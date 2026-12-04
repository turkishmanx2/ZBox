ZIG ?= /usr/local/zig/zig

.PHONY: all test clean run static verify-static
all:
	$(ZIG) build

test:
	$(ZIG) build test

run:
	$(ZIG) build run

static:
	$(ZIG) build static

verify-static: static
	sh scripts/verify-static.sh

clean:
	rm -rf zig-out .zig-cache
