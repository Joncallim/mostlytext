# Hashing, random numbers and integer arithmetic in D2’s Go sources

The scoped [readback](go-numeric-runtime-origins.json) binds four Go 1.24.6
source files and these references to the current D2 distribution. The
selected file set also includes source removed by compilation. Function
names alone cannot rule out retention through inlining.

- Go’s [hash change](https://github.com/golang/go/commit/7beb988a3b935a9db56b9e0544506491c4d5d06a)
  identifies wyhash. The [contemporary reference](https://github.com/wangyi-fudan/wyhash/blob/056d04e13c79e6834205b189276111dabd66743b/wyhash.h#L121)
  has the same three-lane 48-byte block structure and the same state
  constants and multiply/XOR update in wyrand. Go uses its own seed,
  short-input dispatch and final mixing. The browser and both native
  libraries retain named fallback hash and random initialisation code.
  The [Unlicense text](../../licenses/d2-go-wyhash--Unlicense.txt) covers
  the cited source.
- Go’s [PCG-DXSM introduction](https://github.com/golang/go/commit/8631fcbf31334321ce7e32d036e8b150fa1c9d9b)
  uses the four reference state constants and the [PCG output permutation](https://github.com/imneme/pcg-cpp/blob/428802d1a5634f96bcd0705fab379ff0113bcf13/include/pcg_random.hpp#L1015).
  Go uses two 64-bit limbs for the state and specializes the C++ template
  to the 128-bit-state, 64-bit-output case. The preferred source includes
  this file. The browser and both native symbol probes found no named PCG
  body. The C++ header offers Apache 2.0 or MIT and this package preserves
  the [MIT terms](../../licenses/d2-go-pcg-dxsm--MIT.txt) and author credits.
- Go’s [binary GCD change](https://github.com/golang/go/commit/f7475a0af3169d3d91f6071646defcf103393cc0)
  specifically names the [BoringSSL source](https://github.com/google/boringssl/blob/5813c2c10c73d800f1b0d890a7d74ff973abbffc/crypto/fipsmodule/bn/gcd_extra.cc.inc#L169).
  The source and its cited proof bound the positive coefficients and
  halving steps the same way. Go replaces BoringSSL’s fixed iteration
  count and masked updates with branching over its own Nat
  implementation. The two native slices retain the Go function. The
  browser probe found no named GCD body. The source file’s [ISC notice](../../licenses/d2-go-boringssl-binary-gcd--ISC.txt)
  accompanies the port. BoringSSL and the formal proof are reference
  material outside the D2 build inputs.

The source assembler verifies the source files and notices against this
receipt. Installed-notice verification remains part of the exact signed
app check.
