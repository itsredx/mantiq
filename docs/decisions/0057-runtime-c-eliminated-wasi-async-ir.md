# Decision 0057: Runtime.c Eliminated — WASI Async Glue Ported to Codegen IR

Date: 2026-11-28
Status: Accepted
Context: Milestone D follow-up (`docs/jit-design.md`), slice 44

## Problem

After Milestone D, native/python-ext/REPL builds linked zero C runtime —
but ONE consumer remained: wasm32 programs using the async/channel surface
(`spawn`/`await`/`Channel`) pulled `runtime.c` onto the wasm link line for
the `__wasi__` tier's cooperative scheduler and mailbox channels. The
repository and installed trees carried six runtime artifacts
(`runtime.c` ×4, `runtime.o` ×1 + one stale object) that were dead weight
everywhere except that one conditional wasm link.

## Options Considered

1. **Keep runtime.c for wasm-async only** — preserves a C file and a
   conditional link path forever; contradicts the zero-runtime milestone.
2. **Port the `__wasi__` block to program-local IR glue** (chosen) — the
   same pattern used for every other runtime surface.
3. **Ship the async surface only on native** — feature regression on wasm.

## Port (codegen.nz, emit_rt_glue_bodies_32)

runtime.c's `#elif defined(__wasi__)` block is ~174 lines of C: a
cooperative single-threaded scheduler (no threads, no atomics) plus
mailbox channels. Ported as guarded IR templates:

- `MantiqTask { func @0, env @4, result @8, is_done @12 (i32), next @16 }`
  = 20 B; `MantiqChannel { buffer @0, capacity @8, head @16, tail @24,
  count @32, is_closed @40 (i32) }` = 48 B (i64 fields 8-aligned, ptr = i32).
- Scheduler: `@g_wasi_ready_head/tail` globals, `@__wasi_task_enqueue`,
  `@__wasi_run_ready_task` (pop head, run `func(env)` once, mark done).
- `@mantiq_spawn` (enqueue, return task), `@mantiq_await` (drain the ready
  queue until the task is done, self-run when the queue is empty — the C
  semantics exactly).
- Channels: new/send/recv/try_send/try_recv/close/is_closed/len/cap/free —
  malloc'd slots, ring buffer, `recv` pumps the scheduler while empty and
  open. Slot copy/zero are self-contained IR byte loops (no libc
  memcpy/memset declare-collision risk).

Emitted only when `rt_body_missing` reports the symbols undefined —
programs (and std IR) that define their own win. Signatures match the
existing declares and the native futex/pthread tier.

### Port bugs caught by the bisection probe

- Bare `ret` is invalid LLVM IR for void functions (`ret void` required) —
  first template draft parsed as "expected type".
- `append` and `ret` are LLVM keywords — invalid as label names.
- The enqueue `tail->next = task` store initially wrote to `ptr %tail`
  (offset 0 = `func`) instead of offset 16. One spawn never exercises the
  branch (passed); two spawns corrupted the first task's `func` with a
  linear-memory address → `call_indirect` "table index is out of bounds".
  Found by wasm disassembly (double store to task+0 with a select) and a
  1-spawn vs 2-spawn bisect; fixed with an explicit GEP.

## Deletions

- `mantiq/src/runtime.c`, `mantiq/runtime.c` (synced copy),
  `mantiqz/mantiq-compiler/src/runtime.c` (legacy fallback consumer —
  the fallback path itself is deleted below), `compiler-service/mantiq/
  runtime.c`, `compiler-service/mantiq/runtime.o`, `~/.local/lib/mantiq/
  runtime.c`.
- `main.nz`: the `wasm_async_used` call-site scan, `wasm_rt_arg`/
  `wasm_rt_keep` runtime resolution, and all four runtime-carrying wasm
  sprintf variants — the wasm link is now unconditional.
- `has_rt_obj` rebased from `runtime.o` existence to
  `tree_sitter_helper.o` (it was only ever a prebuilt-object proxy for
  choosing helper .o vs .c; runtime.o was never on a link line).
- `dev-sync.sh`: the C Runtime propagation rule removed.

## Verification

- wasm: `test_wasm_concurrency.nz` (spawn/await ×2 + channel send/recv/
  close/len) all PASSED; full wasm suite 9/9.
- Native async probe (spawn/await/channel on the 64-bit futex/pthread
  tier): `native: r1=49 r2=55 v=42`.
- Zero-runtime 3/3 (native, wasm32, no-libc freestanding).
- REPL J0.2 session unchanged (`x=22`).
- Chain gate 50/50 + promotion.

## Consequences

- `runtime.c` no longer exists in any tree; the async surface is
  program-local IR on both native and wasm.
- wasm32 async remains cooperative single-threaded (same semantics as the
  C `__wasi__` tier); true parallelism on wasm stays a J1+ item.
- The tree-sitter `.a`/`.so` artifacts are grammar libraries, NOT runtime
  — untouched.
