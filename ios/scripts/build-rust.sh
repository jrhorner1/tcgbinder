#!/bin/sh
# Builds TCG Binder's Rust core (crates/ffi) for the platform Xcode is building, as a
# static library the app links (project.yml finds it under target/<target>/<profile>).
# Run by Xcode before compiling; runs on its own too, from any folder. Any arguments go
# to cargo (CI passes --locked).
set -eu
cd "$(dirname "$0")/../.."
case "${PLATFORM_NAME:-iphoneos}" in
  iphonesimulator) target=aarch64-apple-ios-sim ;;
  *) target=aarch64-apple-ios ;;
esac
release=""
[ "${CONFIGURATION:-Debug}" = "Release" ] && release="--release"
# Xcode runs scripts with a short PATH. Use the rustup toolchain's own folder first
# (cargo, rustc), not rustup's proxies or another Rust install (such as Homebrew's).
export PATH="$HOME/.cargo/bin:$PATH"
toolchain=$(dirname "$(rustup which cargo)")
export PATH="$toolchain:$PATH"
# Xcode's SDK is the phone's, but build scripts run on this Mac: let the C compiler
# find each SDK itself. The app's minimum iOS version stays (18.0 run on its own).
unset SDKROOT
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-18.0}"
exec cargo build -p tcgbinder-ffi --lib --target "$target" $release "$@"
