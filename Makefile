.PHONY: all run test build-1.0 run-1.0 test-1.0 test-tools

all: build-1.0

run: run-1.0

test: test-tools test-1.0

build-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" all

run-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" run

test-1.0:
	$(MAKE) -C "$(CURDIR)/1.0" test

test-tools:
	python3 -m unittest discover -s "$(CURDIR)/tools/tests" -v
