#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's cargo-fuzz target(s) as sanitized libFuzzer
# binaries (OSS-Fuzz Rust path: cargo-fuzz + ASan via RUSTFLAGS). EDIT per repo.
#
# Runs inside the commit image (RUST mayhem/Dockerfile) as `mayhem` in /mayhem.
# The Rust toolchain + cargo registry live at $CARGO_HOME=/opt/toolchains/rust/cargo
# (pinned by the Dockerfile ENV — absolute, $HOME-independent).
#
# AIR-GAPPED CONTRACT (SPEC §6.5): the PATCH tier re-runs THIS script OFFLINE.
#   - This FIRST build (in CI, online) populates the cargo registry under $CARGO_HOME.
#   - The PATCH re-run resolves crates from that cache. The rlenv runtime exports
#     CARGO_NET_OFFLINE=true for the re-run so cargo won't try to refresh the
#     crates.io index over the (absent) network — so do NOT hard-code `--offline`
#     here (it would break this first, online build).
#   - For a FULLY self-contained image (no runtime flag needed) instead vendor:
#       cargo vendor --versioned-dirs vendor   # commit vendor/ + a .cargo/config.toml
#     with [source.crates-io] replace-with = "vendored-sources".
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' — must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${MAYHEM_JOBS:=$(nproc)}"
# cargo-fuzz has no --jobs flag; cargo reads parallelism from CARGO_BUILD_JOBS.
export CARGO_BUILD_JOBS="$MAYHEM_JOBS"

cd "$SRC"

# OSS-Fuzz Rust libFuzzer+ASan flags. cargo-fuzz sets the ASan flag itself, but we
# pin it explicitly. --cfg fuzzing matches libfuzzer-sys; force-frame-pointers aids
# ASan backtraces. The rlenv PATCH tier prepends `-C debuginfo=2`; we don't fight it.
# DWARF <= 3 (SPEC 6.2 item 10) via RUST_DEBUG_FLAGS.
: "${RUST_DEBUG_FLAGS:=-Cdebuginfo=2 -Zdwarf-version=3}"

# --- test suites first, with the project's NORMAL flags (no sanitizer, no RUSTFLAGS) ---
# build_tests <dir> <cargo test args...> -> prints the test executable's path
build_tests() {
  local dir="$1"; shift
  ( cd "$dir" && env -u RUSTFLAGS cargo test "$@" --no-run --message-format=json 2>/tmp/test-build.err \
    | python3 -c "
import sys, json
for l in sys.stdin:
    try: m = json.loads(l)
    except ValueError: continue
    if m.get('reason') == 'compiler-artifact' and m.get('executable') and m.get('profile', {}).get('test'):
        print(m['executable'])
" ) || { cat /tmp/test-build.err >&2; return 1; }
}
echo "=== building upstream lib unit tests (normal flags) ==="
# Upstream's #[test]s in src/ (tests/e2e.rs needs node, so only --lib). Built in release: the
# debug-assertions build trips the render_logo capacity assert (known-findings/README.md).
lib_exe="$(build_tests "$SRC" --release --lib)"
[ -n "$lib_exe" ] && [ "$(printf '%s\n' "$lib_exe" | wc -l)" = 1 ] || { cat /tmp/test-build.err >&2; echo "ERROR: lib test binary not found" >&2; exit 1; }
cp "$lib_exe" /mayhem/badge-maker-lib-tests
echo "=== building oracle tests (normal flags) ==="
oracle_exe="$(build_tests "$SRC/mayhem/oracle" --release)"
oracle_exe="$(printf '%s\n' "$oracle_exe" | grep '/oracle-' | head -1)"
[ -n "$oracle_exe" ] || { cat /tmp/test-build.err >&2; echo "ERROR: oracle test binary not found" >&2; exit 1; }
cp "$oracle_exe" /mayhem/badge-maker-oracle

# Rust sanitizes via RUSTFLAGS, not the clang $SANITIZER_FLAGS; honor its explicit-empty
# off-switch (--build-arg SANITIZER_FLAGS=) by dropping ASan.
ASAN_RUSTFLAG="-Zsanitizer=address"
# rustc's bundled ASan runtime is prebuilt with DWARF 5 (SPEC 6.2 item 10), so instrument with
# -Zsanitizer=address but link the system clang's ASan runtime instead (-Zexternal-clangrt).
ASAN_LINK="-Zexternal-clangrt -Clinker=clang -Clink-arg=-fsanitize=address"
if [ "${SANITIZER_FLAGS+set}" = set ] && [ -z "$SANITIZER_FLAGS" ]; then ASAN_RUSTFLAG=""; ASAN_LINK=""; fi
# The prebuilt std/compiler_builtins and the C++ libFuzzer carry DWARF 4/5, so rebuild std
# (rust-src is in the image) and compile every C/C++ dependency object with DWARF 3.
export CFLAGS="${CFLAGS:-} -g -gdwarf-3" CXXFLAGS="${CXXFLAGS:-} -g -gdwarf-3"
# Link mayhem/lsan_off.c (__lsan_is_turned_off) into every fuzz binary.
mkdir -p "$SRC/mayhem/fuzz/target"
LSAN_OBJ="$SRC/mayhem/fuzz/target/lsan_off.o"
clang ${SANITIZER_FLAGS:-} -g -gdwarf-3 -c "$SRC/mayhem/lsan_off.c" -o "$LSAN_OBJ"
ASAN_LINK="$ASAN_LINK -Clink-arg=$LSAN_OBJ"
export RUSTFLAGS="${RUSTFLAGS:-} --cfg fuzzing ${ASAN_RUSTFLAG} ${ASAN_LINK} ${RUST_DEBUG_FLAGS} -Cforce-frame-pointers"

# EDIT: the cargo-fuzz crate directory. Use upstream's own fuzz/ when it builds on
# the pinned nightly; otherwise add an ADDITIVE mayhem/fuzz/ crate (leaves upstream
# untouched) and point --fuzz-dir at it.
FUZZ_DIR="mayhem/fuzz"
TRIPLE="x86_64-unknown-linux-gnu"

# Discover every target from the crate's fuzz_targets/ dir (one binary per target).
FUZZ_TARGETS=()
for f in "$FUZZ_DIR"/fuzz_targets/*.rs; do
  FUZZ_TARGETS+=("$(basename "${f%.*}")")
done
[ "${#FUZZ_TARGETS[@]}" -gt 0 ] || { echo "ERROR: no fuzz targets under $FUZZ_DIR/fuzz_targets/" >&2; exit 1; }

echo "=== cargo fuzz build (image nightly, ASan via RUSTFLAGS) ==="
echo "RUSTFLAGS=$RUSTFLAGS"
echo "targets: ${FUZZ_TARGETS[*]}"

# Use the image's DEFAULT toolchain (the Dockerfile pinned it). A `+toolchain`
# override would make rustup try to install another channel into the locked /opt/rust.
for t in "${FUZZ_TARGETS[@]}"; do
  echo "--- building fuzz target: $t ---"
  cargo fuzz build --fuzz-dir "$FUZZ_DIR" -O --debug-assertions --build-std "$t"
  bin="$SRC/$FUZZ_DIR/target/$TRIPLE/release/$t"
  [ -x "$bin" ] || { echo "ERROR: expected fuzz binary not found at $bin" >&2; exit 1; }
  cp "$bin" "/mayhem/$t"     # EDIT the output path/name to match your Mayhemfile target:
  echo "built /mayhem/$t"
done

# (done above) the oracle test suite — with the project's NORMAL flags (a
# clean, non-sanitized build) — so mayhem/test.sh only RUNS it. e.g.:
#   cargo test --no-run -p <crate> --no-default-features
echo "build.sh complete"
