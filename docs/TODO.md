# TODO — Known Gaps & Improvements

Working list of known limitations and quality improvements. Items are
ordered by impact. Landed items move to the bottom changelog.

## 1. Error reporting (wrong-error-class bugs)

These produce misleading errors or invalid IR instead of clean
diagnostics. Found via `probes/p33c.nz` and the self-JIT work.

- [ ] **wasm32 List[i64] runtime reads are wrong** (found 2026-12-02 by
  the new stage4 canary, pre-existing — old compiler emits the same):
  `/tmp/opencode/canary.nz` — `xs.length()` in a `while` condition
  yields 0 (loop never runs) and `xs[5] + xs[0]` yields 147 (native:
  49). Appends work; reads don't. Suspect wasm32 pointer-size math in
  List element addressing (8- vs 12-byte stride or usize truncation).
  Native target is correct. NOTE: suite's wasm checks are
  compile-only (`svc_test.nz`); nothing executes wasm List reads in
  CI — the canary should run in the release workflow.

- [ ] **Implicit String→cstr coercion passes the struct address** (found
  2026-12-03): `sb.append(s)` where `s as String` and append expects
  cstr appends GARBAGE (the String struct's own bytes — pointer bytes
  → strlen nondeterministic 4/5). Explicit `s.data to cstr` works.
  Repro: /tmp/opencode/sbdbg3.nz pattern —
  `String.make("hello")` → `sb.append(s)` → `sb.append("!")` → print
  sb.data: garbage between. Suspect the implicit coercion at
  method-call argument position does not deref to .data (or resolves
  the call against the wrong overload). Also affected: any implicit
  coercion site, not just StringBuilder.append.

- [ ] **Native link: `|| clang` fallback has shifted arguments** (found
  2026-12-02 in the release CI): the last element of the link chain
  (main.nz ~1263) feeds clang misaligned args — output file treated as
  input (`clang: error: no such file or directory: 'nizam'`,
  `' -ltree-sitter-mantiq'` as a filename). Masked whenever `zig cc`
  (first choice) is present, which is why local builds never hit it.
  Also: clang <15 cannot consume the emitted `.ll` at all (`ptr`
  opaque-pointer types rejected; clang 14 on ubuntu-22.04 fails with
  `expected type`) — the release workflow installs zig 0.14.1 for the
  link. gcc cannot read `.ll` either.

- [ ] **Fn-type param mismatch not checked at sema** (p33c): passing a
  non-fn value for a `fn(...) as ...` parameter (e.g.
  `apply_op(14, 21)` where the param is `fn(i32) as i32`) compiles to
  invalid IR (`store { ptr, ptr } 14, ...` — "integer constant must
  have integer type" at clang, plus cascading linker noise). Needs a
  sema E-code: "expected fn type, got i32". The p33c probe file itself
  is also wrong (committed without ever passing a fn) — fix it to
  actually test first-class fn passing (verified working: r=42).
- [ ] **Inline `if cond: a else: b` inside variadic printf args** emits
  `void null` into the call (broken `.ll`, build fails with confusing
  clang errors). Workaround: precompute into locals. Should either be
  supported or rejected with a clear message at sema.
- [ ] **Hex literal edge cases** (`0xFFFFFFFFFFFFFFFF`) fail sema as
  "undeclared variable" — misleading; should parse as a numeric literal
  or report a literal-range error. Workaround: `-1 to i64`.
- [ ] **One-line fn body** (`fn f(v as i32) as i32: return v+5`) is a
  parser limitation with no hint. At minimum, a parser error pointing
  at the multi-line form.
- [ ] **REPL blank-line delimiter vs fn bodies with internal blank
  lines** fragments the body into orphan blocks that surface as E0101
  "undeclared variable" at the fragment's first line — far from the
  cause. Should detect a blank line inside a fn body and say so.
- [ ] **Missing-import silent zeros**: calling a stdlib fn
  (e.g. `String.make`) without the import snippet compiles but returns
  a zero value (`len=0 data=(null)`) instead of an "unknown function"
  error. Fixed for REPL sessions by import resolution (`0594729`), but
  the silent-zero path still exists outside the import flow.

## 2. JIT / hot-reload gaps (Flutter-style UI target)

Documented in `docs/jit-design.md` (self-JIT addendum). In order:

- [ ] **Per-module `.so` cache keyed by module hash** — today the whole
  session recompiles per snippet (~linear in session size). UI scale
  wants recompile-only-changed-modules.
- [ ] **Forward refs across snippets** fail at sema (E0101) — modules
  must load leaves-first. Fix = lazy cross-module resolution (defer
  undefined-symbol binding to load time instead of sema rejection).
- [ ] **Struct-layout changes = hot restart** (by-value aggregate ABI).
  Detect and emit a clear "restart required" message rather than
  silently mixing layouts.
- [ ] **Fn-pointer/indirect calls bind at first load** — a redefined fn
  reached only through a stored pointer keeps the old body. Options:
  dispatch-table indirection for `fn`-typed globals, or document as a
  reload semantic.

## 3. Distribution prerequisites (before apt/pacman packages)

- [x] **Installed-`std` fallback in import resolution** (DONE 2026-12-02):
  sema now falls back to `NIZAM_STD_PATH` env, then
  `<compiler_lib_dir()>` (the root containing `std/`, e.g.
  `/usr/lib/mantiq`) when no project-local `std/` is found. Verified:
  compiles + runs from a neutral dir against a fake install
  (`~/.local/lib/mantiq`), both env and lib-dir paths.
- [x] **`runtime.c` dropped from the lib-dir probe** (DONE 2026-12-02):
  Milestone D removed runtime.c from the repo but every
  `compiler_lib_dir()` probe still required it — all probes failed
  (packaging blocker). Now keys on `tree_sitter_helper.c` +
  `libtree-sitter-mantiq.so`; packages ship a precompiled
  `tree_sitter_helper.o` (link prefers it; no tree-sitter headers
  needed at user compile time).
- [ ] **`nizam version` stamping**: `version` reports v0.1.0; wire a
  build-time version define so release builds stamp automatically.

## 3a. Release workflow status (v0.1.0 GREEN, 2026-12-03)

- [x] **First packaged release**: run 47002243959, all 4 jobs green.
  Assets: tar.gz / deb / rpm / pkg.tar.zst.
- [x] **Packaging bugs fixed along the way** (each found via CI):
  - checkout `path: mantiq` (steps `cd` into it)
  - SONAME on `libtree-sitter-mantiq.so` — without it zig cc bakes the
    absolute link-time path into NEEDED; RUNPATH can't redirect
  - zig shim: native `zig cc` defaults to `-mcpu=native` (AVX2 SIGILL
    on older hosts) — link now cross-targets
    `x86_64-linux-gnu.2.17` (baseline CPU, glibc 2.17)
  - nfpm trailing-slash dir srcs flatten — explicit contents
  - runner clang 14 rejects opaque-pointer `.ll`; gcc can't read IR at
    all → link with `zig cc` (zig 0.14.1 fetched directly;
    mlugg/setup-zig 404s)
  - `patchelf --set-rpath '$ORIGIN:$ORIGIN/../lib/mantiq'` after build
- [ ] **AUR `nizam`/`nizam-bin` PKGBUILD** (one-time AUR push; uses the
  release tarball as source)
- [x] **apt repo recipe** (DONE 2026-12-03): workflow job builds
  pool/ + dists/stable (dpkg-scanpackages + apt-ftparchive Release)
  and pushes to the gh-pages branch (peaceiris action). Package
  metadata verified on the branch. Users:
  `deb [trusted=yes arch=amd64] https://nizam-mantiq-lang.github.io/mantiq stable main`
  NOTE: **GitHub Pages serving needs enabling once, by a repo admin**:
  Settings -> Pages -> Source "Deploy from a branch" -> gh-pages /root.
  Until then the URL 404s. Unsigned repo — add a GPG secret later.
- [x] **canaries in the release workflow** (DONE 2026-12-03, green):
  `probes/canary.nz` — native run hard-gated to the exact expected
  output (`canary: r1=89 r2=147 v=49 s=hello sb=10`); wasm32 leg
  build-gated + wasmtime run advisory until the List bug is fixed.

---

## Landed

- 2026-12-01 — Self-JIT feasibility (`0594729`, `2f8a552`): REPL import
  resolution, aggregate runtime-init lift, repl_mode gate; demo + docs.
- 2026-12-01 — J2 slice 3 (`45223da`, `2c27059`): RSS recycle +
  WASI setrlimit shim.
