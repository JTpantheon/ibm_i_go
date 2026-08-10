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
