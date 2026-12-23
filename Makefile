.PHONY: all run test build-1.0 run-1.0 test-1.0

all: build-1.0

run: run-1.0

test: test-1.0

build-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" all

run-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" run

test-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" test
