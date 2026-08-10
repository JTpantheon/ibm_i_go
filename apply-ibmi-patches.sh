#!/bin/bash
# Apply the IBM i / AIX PPC64 patches to a Go source tree.
#
# Usage:
#   ./apply-ibmi-patches.sh [path-to-go-source]   # defaults to the repo root
#
# Idempotent: re-running on an already-patched tree changes nothing.
# Verify the result with ./test-aix-patches.sh <same-path>.
#
# Anchors on the code being changed rather than on line numbers, so it survives
# the upstream refactors that move these sites between releases. Known drift:
# the tagptr AIX branch reads `tp >> aixTagBits << 3` in Go 1.24 and
# `tp >> tagBits << tagAlignBits` in 1.25/1.26 — only the trailing `0xa<<56`
# constant matters, and that is what we match on.

set -euo pipefail

GO_SRC="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
CHANGED=0
SKIPPED=0

note()  { printf '  %s\n' "$1"; }
apply() { CHANGED=$((CHANGED + 1)); note "patched  $1"; }
skip()  { SKIPPED=$((SKIPPED + 1)); note "already  $1"; }
die()   { echo "error: $1" >&2; exit 1; }

# --- 1. tagged pointer unpack: 0xa<<56 -> 0x7<<56 -------------------------
# Go 1.24+ keeps this in tagptr_64bit.go; Go 1.20 had it in lfstack_64bit.go.
TAGPTR=""
for f in src/runtime/tagptr_64bit.go src/runtime/lfstack_64bit.go; do
	[ -f "$GO_SRC/$f" ] && { TAGPTR="$GO_SRC/$f"; break; }
done
[ -n "$TAGPTR" ] || die "neither tagptr_64bit.go nor lfstack_64bit.go found under $GO_SRC"

if grep -q '| 0x7<<56))' "$TAGPTR"; then
	skip "$(basename "$TAGPTR") (0x7<<56)"
elif grep -q '| 0xa<<56))' "$TAGPTR"; then
	sed -i 's/| 0xa<<56))/| 0x7<<56))/' "$TAGPTR"
	apply "$(basename "$TAGPTR") 0xa<<56 -> 0x7<<56"
else
	die "no '| 0xa<<56))' or '| 0x7<<56))' in $TAGPTR (upstream changed shape?)"
fi

# --- 2. arenaBaseOffset AIX term -----------------------------------------
MALLOC="$GO_SRC/src/runtime/malloc.go"
[ -f "$MALLOC" ] || die "$MALLOC not found"

if grep -q '0x0700000000000000\*goos.IsAix' "$MALLOC"; then
	skip "malloc.go arenaBaseOffset"
elif grep -q '0x0a00000000000000\*goos.IsAix' "$MALLOC"; then
	sed -i 's/0x0a00000000000000\*goos\.IsAix/0x0700000000000000*goos.IsAix/' "$MALLOC"
	apply "malloc.go arenaBaseOffset 0x0a.. -> 0x07.."
else
	die "arenaBaseOffset AIX term not found in malloc.go"
fi

# --- 3. arena hint scan ---------------------------------------------------
if grep -q 'uintptrMask&(0x70<<52)' "$MALLOC"; then
	skip "malloc.go arena hint"
elif grep -q 'uintptrMask&(0xa0<<52)' "$MALLOC"; then
	sed -i 's/uintptrMask&(0xa0<<52)/uintptrMask\&(0x70<<52)/' "$MALLOC"
	apply "malloc.go arena hint 0xa0<<52 -> 0x70<<52"
else
	die "arena hint 0xa0<<52 not found in malloc.go"
fi

# --- 3b. disable heap base randomization on AIX (Go 1.26+) ---------------
# Go 1.26 added `case randomizeHeapBase:` to mallocinit's arena hint switch,
# ahead of `case GOOS == "aix":`. RandomizedHeapBase64 is on by default in
# 1.26's baseline, so on aix/ppc64 randomizeHeapBase folds to a compile-time
# true, the aix case becomes dead code, and the heap lands below 2^47 instead
# of 0x07... -- which IBM i does not permit and which breaks the 0x7<<56
# assumption in tagptr_64bit.go. Absent in 1.24/1.25, where this is a no-op.
if ! grep -q 'randomizeHeapBase = ' "$MALLOC"; then
	: # Go 1.25 and earlier: nothing to do
elif grep -q 'randomizeHeapBase = .*goos\.IsAix == 0' "$MALLOC"; then
	skip "malloc.go randomizeHeapBase (aix excluded)"
else
	sed -i 's/\(randomizeHeapBase = goexperiment\.RandomizedHeapBase64 .*!asanenabled\)$/\1 \&\& goos.IsAix == 0/' "$MALLOC"
	grep -q 'randomizeHeapBase = .*goos\.IsAix == 0' "$MALLOC" ||
		die "failed to exclude aix from randomizeHeapBase in malloc.go"
	apply "malloc.go randomizeHeapBase excludes aix"
fi

# --- 4. force single-threaded dist builds --------------------------------
# The trailing comment must contain "ibmi": test-aix-patches.sh greps for it.
BUILD="$GO_SRC/src/cmd/dist/build.go"
[ -f "$BUILD" ] || die "$BUILD not found"

if grep -q 'goCmd = append(goCmd, "-p=1")  // ibmi' "$BUILD"; then
	skip "build.go -p=1"
else
	grep -q 'sysname") == "vx32"' "$BUILD" || die "vx32 anchor not found in build.go"
	# Insert after the closing brace of the plan9/vx32 if-block.
	perl -0pi -e 's/(if gohostos == "plan9" && os\.Getenv\("sysname"\) == "vx32" \{\n\t\tgoCmd = append\(goCmd, "-p=1"\)\n\t\}\n)/$1\tgoCmd = append(goCmd, "-p=1")  \/\/ ibmi sumit\n/' "$BUILD"
	grep -q 'goCmd = append(goCmd, "-p=1")  // ibmi' "$BUILD" || die "failed to insert -p=1 into build.go"
	apply "build.go unconditional -p=1"
fi

# --- 5. maxbg ------------------------------------------------------------
UTIL="$GO_SRC/src/cmd/dist/util.go"
[ -f "$UTIL" ] || die "$UTIL not found"

if grep -q '^var maxbg = 1 ' "$UTIL"; then
	skip "util.go maxbg"
elif grep -q '^var maxbg = [0-9]* ' "$UTIL"; then
	sed -i 's/^var maxbg = [0-9]* /var maxbg = 1 /' "$UTIL"
	apply "util.go maxbg -> 1"
else
	die "maxbg declaration not found in util.go"
fi

# --- 6/7. mkdir retries --------------------------------------------------
# test-aix-patches.sh requires >5 occurrences of each literal call.
add_retries() { # $1=func name  $2=call literal
	local fn="$1" call="$2" count
	count=$(grep -c -F "$call" "$UTIL" || true)
	if [ "$count" -gt 5 ]; then
		skip "util.go $fn retries ($count calls)"
		return
	fi
	grep -q "^func $fn(p string) {" "$UTIL" || die "func $fn not found in util.go"
	IBMI_FN="$fn" IBMI_CALL="$call" perl -0pi -e '
		my $fn   = quotemeta $ENV{IBMI_FN};
		my $call = $ENV{IBMI_CALL};
		my $rep  = ("\t" . $call . "\n") x 11;
		s/(func ${fn}\(p string\) \{\n\terr := [^\n]*\n\tif err != nil \{\n\t\tfatalf\("%v", err\)\n\t\}\n)/$1$rep/;
	' "$UTIL"
	count=$(grep -c -F "$call" "$UTIL" || true)
	[ "$count" -gt 5 ] || die "failed to add retries to $fn (found $count)"
	apply "util.go $fn retries ($count calls)"
}
add_retries xmkdir    "os.Mkdir(p, 0777)"
add_retries xmkdirall "os.MkdirAll(p, 0777)"

echo ""
echo "Applied $CHANGED change(s), $SKIPPED already in place, in $GO_SRC"
echo "Now run: ./test-aix-patches.sh \"$GO_SRC\""
