# Known finding: logo render capacity assert

`render_logo` (src/render/renderers/logo.rs:46,65) preallocates `RAW_STR_LEN (47) + NUM_STR_LEN (14) + url.len()`
bytes and then asserts (under `debug_assertions`) that the buffer never reallocated. The fixed `<image ...>`
markup is 51 bytes, so only 10 bytes are left for the four decimal numbers (x, y, width, height = 2 digits).
A logo whose width needs six or more digits (for example `Logo::LogoImage { width: 1_000_000, .. }`) overflows
the preallocation, reallocates and fails `assert_eq!(start_cap, buffer.capacity())`.
Release builds are unaffected (only a realloc).

The `logo` target takes width as `u16` and padding as `i16`, which stays inside the budget; the `svg` target sets
no logo. Upstream's lib unit tests are built in release for the same reason (`mayhem/build.sh`).
