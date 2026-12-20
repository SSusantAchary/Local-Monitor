.PHONY: build test run package

build:
	MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --release --manifest-path engine/Cargo.toml --locked
	CLANG_MODULE_CACHE_PATH="$(CURDIR)/.build/clang-cache" swift build -c release $(SWIFT_BUILD_FLAGS)

test:
	cargo test --manifest-path engine/Cargo.toml --locked
	MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --release --manifest-path engine/Cargo.toml --locked
	MACOSX_DEPLOYMENT_TARGET=15.0 CLANG_MODULE_CACHE_PATH="$(CURDIR)/.build/clang-cache" swift test $(SWIFT_BUILD_FLAGS)
	$(MAKE) build

run: build
	.build/release/LocalMonitor

package: build
	scripts/package-app.sh
	scripts/package-dmg.sh
