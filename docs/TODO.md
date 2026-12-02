# TODO — Known Gaps & Improvements

Working list of known limitations and quality improvements. Items are
ordered by impact. Landed items move to the bottom changelog.

## 1. Error reporting (wrong-error-class bugs)

These produce misleading errors or invalid IR instead of clean
diagnostics. Found via `probes/p33c.nz` and the self-JIT work.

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

- [ ] **Installed-`std` fallback in import resolution**: sema's
  `from std.x import ...` walk-up only probes project-local `std/`
  dirs. For distro installs (`/usr/lib/mantiq/std`) it must fall back
  to `<compiler_lib_dir()>/std` (and honor a `NIZAM_STD_PATH` env).
  Without this, every user project needs a vendored `std/` copy —
  packaging blocked on this.
- [ ] **`runtime.c` in the lib dir probe**: `compiler_lib_dir()` probes
  require `runtime.c` alongside `tree_sitter_helper.c` +
  `libtree-sitter-mantiq.so`, but native builds no longer link
  `runtime.c` (Milestone D). The probe should stop requiring it (or the
  package should keep shipping it as glue for user programs — decide
  which semantics are intended).
- [ ] **Version stamping**: confirm `nizam version` reports the package
  version; wire a build-time version define for release builds.

---

## Landed

- 2026-12-01 — Self-JIT feasibility (`0594729`, `2f8a552`): REPL import
  resolution, aggregate runtime-init lift, repl_mode gate; demo + docs.
- 2026-12-01 — J2 slice 3 (`45223da`, `2c27059`): RSS recycle +
  WASI setrlimit shim.
