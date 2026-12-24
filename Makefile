.PHONY: build test test-pasteboard test-rehearsal check run

build:
	@Scripts/build

test:
	@Scripts/test

test-pasteboard:
	@Scripts/test --pasteboard

test-rehearsal:
	@mkdir -p .build
	@swiftc -swift-version 5 -module-cache-path .build/swift-cache Tests/OfflineRehearsal.swift -o .build/OfflineRehearsal
	@.build/OfflineRehearsal

check: test test-pasteboard

run:
	@test -d "build/Key Cosplay.app" || Scripts/build
	@open "build/Key Cosplay.app"
