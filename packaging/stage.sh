#!/usr/bin/env bash
# Stage the installed-file layout for distro packaging.
#
#   ./packaging/stage.sh <nizam-binary> <mantiq-repo-root> <staging-dir>
#
# Produces the FHS layout the compiler's lib-dir probe expects
# (see tree_sitter_helper.c compiler_lib_dir):
#   <stage>/usr/bin/nizam
#   <stage>/usr/lib/mantiq/{runtime.c,tree_sitter_helper.c,
#                          libtree-sitter-mantiq.so,libtree-sitter-mantiq.a}
#   <stage>/usr/lib/mantiq/std/**          (installed stdlib)
set -euo pipefail

BIN="$1"
ROOT="$2"
STAGE="$3"

rm -rf "$STAGE"
mkdir -p "$STAGE/usr/bin" "$STAGE/usr/lib/mantiq"

cp "$BIN" "$STAGE/usr/bin/nizam"

# Precompile the link glue so user programs don't need tree-sitter
# headers at compile time (the link prefers tree_sitter_helper.o when
# present). Headers dir: repo ships none; use tree-sitter core include
# from the local install or the cargo registry checkout.
if [ ! -f "$ROOT/tree_sitter_helper.o" ]; then
    TS_INC=""
    for d in "$ROOT/vendor" "$HOME/.local/lib/mantiq/include" /usr/local/lib/mantiq/include /usr/include; do
        if [ -f "$d/tree_sitter/api.h" ]; then TS_INC="$d"; break; fi
    done
    if [ -z "$TS_INC" ]; then
        echo "stage.sh: no tree_sitter/api.h found (need it to precompile the glue)" >&2
        exit 1
    fi
    cc -c -fPIC -O2 -std=c11 -D_DEFAULT_SOURCE -D_POSIX_C_SOURCE=200809L \
       "$ROOT/tree_sitter_helper.c" -I"$TS_INC" -o "$ROOT/tree_sitter_helper.o"
fi

# Lib dir contents required by compiler_lib_dir()'s probe (runtime.c is
# gone — Milestone D; the probe keys on the link glue + parse lib).
# tree_sitter_helper.o is the precompiled glue: user-program links use
# it when present (no tree-sitter headers needed at user compile time).
for f in tree_sitter_helper.c tree_sitter_helper.o libtree-sitter-mantiq.so libtree-sitter-mantiq.a; do
    if [ ! -f "$ROOT/$f" ]; then
        echo "stage.sh: missing $ROOT/$f" >&2
        exit 1
    fi
    cp "$ROOT/$f" "$STAGE/usr/lib/mantiq/"
done

# Installed stdlib: sema falls back to <lib-dir>/std when no
# project-local std/ is found (NIZAM_STD_PATH overrides both).
cp -r "$ROOT/std" "$STAGE/usr/lib/mantiq/std"

# License file ships in the tarball (usr/share/licenses/nizam/).
if [ -f "$ROOT/LICENSE" ]; then
    mkdir -p "$STAGE/usr/share/licenses/nizam"
    cp "$ROOT/LICENSE" "$STAGE/usr/share/licenses/nizam/LICENSE"
fi

echo "staged: $(du -sh "$STAGE" | cut -f1) in $STAGE"
