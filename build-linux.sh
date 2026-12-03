#!/bin/bash
# Build the AIX-patched Go toolchain on Linux (or macOS), the counterpart to
# the `cd src && make.bat` instructions used on Windows.
#
# The AIX PPC64 patches are target-gated (GOOS == "aix"), not host-gated, so the
# same tree produces an identical aix/ppc64 cross-compiler on any host Go supports.
#
# Usage:
#   ./build-linux.sh                 # verify patches, then build the toolchain
#   ./build-linux.sh --skip-verify   # build without re-checking the patches
#
# Requires an existing Go >= 1.22.6 for bootstrap. Set GOROOT_BOOTSTRAP to
# override autodetection.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_VERIFY=0

for arg in "$@"; do
	case "$arg" in
		--skip-verify) SKIP_VERIFY=1 ;;
		-h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "${BASH_SOURCE[0]}"; exit 0 ;;
		*) echo "unknown option: $arg" >&2; exit 2 ;;
	esac
done

if [ "$SKIP_VERIFY" -eq 0 ]; then
	echo "==> Verifying AIX PPC64 patches"
	"$REPO_ROOT/test-aix-patches.sh" "$REPO_ROOT"
	echo ""
fi

# Locate a bootstrap toolchain (Go >= 1.22.6, see src/make.bash).
if [ -z "${GOROOT_BOOTSTRAP:-}" ]; then
	if command -v go >/dev/null 2>&1; then
		GOROOT_BOOTSTRAP="$(go env GOROOT)"
	else
		echo "error: no 'go' on PATH and GOROOT_BOOTSTRAP is unset." >&2
		echo "Install Go >= 1.22.6 or set GOROOT_BOOTSTRAP to an existing Go tree." >&2
		exit 1
	fi
fi
export GOROOT_BOOTSTRAP

# The bootstrap floor rises between Go releases (1.24/1.25 want >= 1.22.6,
# 1.26/1.27 want >= 1.24.6). Check it here rather than letting make.bash fail
# partway in with a less obvious message.
BOOTGO="$(sed -n 's/^bootgo=\([0-9.]*\).*/\1/p' "$REPO_ROOT/src/make.bash" | head -1)"
HAVE="$("$GOROOT_BOOTSTRAP/bin/go" env GOVERSION 2>/dev/null | sed 's/^go//')"
if [ -n "$BOOTGO" ] && [ -n "$HAVE" ]; then
	if [ "$(printf '%s\n%s\n' "$BOOTGO" "$HAVE" | sort -V | head -1)" != "$BOOTGO" ]; then
		echo "error: this tree needs a Go >= $BOOTGO bootstrap, but" >&2
		echo "       $GOROOT_BOOTSTRAP is go$HAVE." >&2
		echo "Set GOROOT_BOOTSTRAP to a newer Go tree (a toolchain built from" >&2
		echo "this repo's go1.24 branch works for the go1.26 and go1.27 branches)." >&2
		exit 1
	fi
fi

echo "==> Bootstrapping with $GOROOT_BOOTSTRAP ($("$GOROOT_BOOTSTRAP/bin/go" version))"
echo "==> Building toolchain (single-threaded: the maxbg=1 / -p=1 patches make this slow)"
echo ""

cd "$REPO_ROOT/src"
bash make.bash

cat <<EOF

==> Done. Patched toolchain: $REPO_ROOT/bin/go

To cross-compile for IBM i / AIX PPC64:

    export GOROOT="$REPO_ROOT"
    export PATH="\$GOROOT/bin:\$PATH"
    GOOS=aix GOARCH=ppc64 go build -o myapp ./...

For cgo builds add CGO_ENABLED=1 and point CC at a ppc64-aix cross-gcc.
Transfer the binary to the target in binary mode, then chmod +x it.
EOF
