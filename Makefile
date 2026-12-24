.PHONY: build test test-pasteboard check run

build:
	@Scripts/build

test:
	@Scripts/test

test-pasteboard:
	@Scripts/test --pasteboard

check: test test-pasteboard

run:
	@test -d "build/Key Cosplay.app" || Scripts/build
	@open "build/Key Cosplay.app"
