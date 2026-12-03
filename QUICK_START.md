# Quick Start Guide: Building Go for AIX PPC64 Cross-Compilation

This guide provides quick instructions for building and using Go with AIX PPC64 support.

**Build hosts:** Windows and Linux (macOS works too). The AIX patches are gated on
the *target* (`GOOS == "aix"`), not on the build host, so both hosts produce an
equivalent `aix/ppc64` cross-compiler. Pick the column that matches your machine.

## Choose Your Go Version

| Version | Status | Use Case |
|---------|--------|----------|
| **1.27.4** | ✅ Ready to use (this repository) | Current, patches applied |
| **1.20.5** | 📝 Older, see tags/branches | Stable, proven solution |
| **1.26.x** | 📝 See the `go1.26` branch | Previous release line |
| **1.25.x** | 📝 See the `go1.25` branch | Older release line |

## Option 1: Use This Repository (Go 1.27.4)

This repository already contains Go 1.27.4 with the AIX patches applied.

### Build from Source

**Windows:**

```batch
REM Clone this repository
git clone https://github.com/darkace1998/win_ibmigo.git
cd win_ibmigo\src

REM Build Go
call make.bat

REM Set environment
set GOROOT=%CD%\..
set PATH=%GOROOT%\bin;%PATH%
```

**Linux / macOS:**

```bash
# Clone this repository
git clone https://github.com/darkace1998/win_ibmigo.git
cd win_ibmigo

# Verify the patches, then build Go
./build-linux.sh          # wrapper; or run: cd src && ./make.bash

# Set environment
export GOROOT=$PWD
export PATH=$GOROOT/bin:$PATH
```

### Cross-Compile for AIX

**Windows:**

```batch
REM Set target platform
set GOOS=aix
set GOARCH=ppc64
set CGO_ENABLED=1
set CC=path\to\ppc64-aix-gcc

REM Build your application
go build -o myapp myapp.go
```

**Linux / macOS:**

```bash
# Pure Go (no cgo) needs no cross C compiler at all
GOOS=aix GOARCH=ppc64 CGO_ENABLED=0 go build -o myapp myapp.go

# With cgo, point CC at a ppc64-aix cross gcc
GOOS=aix GOARCH=ppc64 CGO_ENABLED=1 CC=/path/to/ppc64-aix-gcc go build -o myapp myapp.go
```

Verify the result is an AIX binary rather than a host binary:

```bash
file myapp        # => 64-bit XCOFF executable or object module
```

Do not add `.exe` to the output name — the target is AIX, not Windows.

## Option 2: Patch a Different Go Version Yourself

Use this if you need a Go version other than the one in this repository (for
example 1.25.4, or a newer 1.24.x patch release).

### Step 1: Download Official Go Source

```batch
REM Download from GitHub
git clone --depth 1 --branch go1.27.4 https://github.com/golang/go.git go1.27.4
REM OR for Go 1.25.4
git clone --depth 1 --branch go1.25.4 https://github.com/golang/go.git go1.25.4
```

### Step 2: Apply AIX Patches

Follow the detailed instructions in [`AIX_PATCHES_GO_1.24_1.25.md`](./AIX_PATCHES_GO_1.24_1.25.md)

**Files to modify:**
- `src/runtime/tagptr_64bit.go`
- `src/runtime/malloc.go` (2 changes)
- `src/cmd/dist/build.go`
- `src/cmd/dist/util.go` (3 changes)

**Quick patch summary:**
1. Change memory addresses: `0xa` → `0x7`, `0x0a00...` → `0x0700...`
2. Force single-threaded builds: Add `-p=1` flag
3. Reduce parallelism: `maxbg = 1`
4. Add mkdir retries for IBM i file system

Verify the patches landed with the included script (works on Linux, macOS, and
Windows via Git Bash / WSL):

```bash
./test-aix-patches.sh /path/to/go1.27.4
```

### Step 3: Build Patched Go

**Windows:**

```batch
cd go1.27.4\src
REM or cd go1.25.4\src

REM Build Go toolchain
call make.bat
```

**Linux / macOS:**

```bash
cd go1.27.4/src   # or cd go1.25.4/src
./make.bash
```

### Step 4: Cross-Compile

Same as Option 1 - set environment and build.

## Prerequisites

### On the Build Machine (Windows or Linux)

1. **Go Bootstrap Compiler** — Go 1.24.6 or later for Go 1.26/1.27 (1.22.6+ for 1.24/1.25)
   (Go 1.17.13+ only suffices for the older Go 1.20.5 tree)
   - Download from: https://go.dev/dl/, or install your distro's `golang` package
   - Set `GOROOT_BOOTSTRAP` if not in a standard location

2. **C Compiler** (Optional, for CGO on the *host*)
   - Windows: MinGW-w64 or similar
   - Linux: `gcc` from your distro

3. **AIX Cross-Compiler** (Only needed for `CGO_ENABLED=1` AIX targets)
   - GCC for PPC64 AIX, configured for cross-compilation
   - Not required for pure-Go programs — use `CGO_ENABLED=0`

### On IBM i AIX (Target Machine)

1. **IBM i 7.4, 7.5 or later** (7.5 recommended for Power10 hardware)
   - The patches support both IBM i 7.4 and 7.5 identically
   - Memory addressing is compatible across both versions
   - AIX 7.2 binary compatibility maintained
2. **GCC 10** or later
   ```bash
   yum install gcc-10
   ```
3. **Required libraries** (if using ODBC/database features)
   ```bash
   yum install unixODBC unixODBC-devel libodbc2 ibm-iaccess
   ```

## Testing Your Build

### 1. Verify Go Installation

```
go version
```

Should report the patched version and your **host** platform, e.g.
`go version go1.27.4 windows/amd64` or `go version go1.27.4 linux/amd64`.

### 2. Test Cross-Compilation

Create a simple test program:

```go
// hello.go
package main

import "fmt"

func main() {
    fmt.Println("Hello from AIX!")
}
```

Build for AIX — **Windows:**

```batch
set GOOS=aix
set GOARCH=ppc64
set CGO_ENABLED=0
go build -o hello hello.go
```

**Linux / macOS:**

```bash
GOOS=aix GOARCH=ppc64 CGO_ENABLED=0 go build -o hello hello.go
file hello    # => 64-bit XCOFF executable or object module
```

### 3. Deploy to IBM i

```bash
# On IBM i AIX system
chmod +x hello
./hello
# Should output: Hello from AIX!
```

## Common Issues

### Issue: "Cannot find GOROOT_BOOTSTRAP"

**Solution** — point it at your existing Go installation:

```batch
REM Windows
set GOROOT_BOOTSTRAP=C:\Go
```

```bash
# Linux / macOS
export GOROOT_BOOTSTRAP=$(go env GOROOT)
```

For Go 1.26 and 1.27 the bootstrap toolchain must be **Go 1.24.6 or newer** (1.22.6+ for Go 1.24/1.25).

### Issue (Linux): `go build` still uses the system Go

**Solution:** `GOROOT`/`PATH` must point at this tree, and you must invoke the
binary from it:

```bash
export GOROOT=/path/to/win_ibmigo
export PATH=$GOROOT/bin:$PATH
go version    # must report go1.27.4, not your distro's version
```

Using an absolute path (`$GOROOT/bin/go build ...`) avoids the ambiguity entirely.

### Issue: Build fails with parallelism errors

**Solution:** Verify `maxbg = 1` and `-p=1` patches were applied correctly.

### Issue: Binary crashes on AIX with "invalid memory address"

**Solution:** Verify all memory address patches (0xa → 0x7) were applied.

### Issue: "mkdir: cannot create directory"

**Solution:** Verify mkdir retry patches were applied in `util.go`.

## Performance Notes

- **Build Time**: Patched builds are slower due to single-threading (`-p=1`)
- **Runtime**: No performance impact on compiled binaries
- **Binary Size**: Same as standard Go builds

## Additional Resources

- **Detailed Patch Guide**: [`AIX_PATCHES_GO_1.24_1.25.md`](./AIX_PATCHES_GO_1.24_1.25.md)
- **Verification Report**: [`VERIFICATION_REPORT.md`](./VERIFICATION_REPORT.md)
- **Go Issue Tracker**: https://github.com/golang/go/issues/45017
- **Parent Project**: https://github.com/onlysumitg/ibmigo

## Support

For issues specific to:
- **AIX patches**: Open an issue in this repository
- **Go language**: Use official Go channels (golang-nuts, GitHub)
- **IBM i setup**: Consult IBM i documentation

## Credits

These patches are based on research and work by:
- Micah Kimel
- Mike Measel
- rfx77 and the Go community
- onlysumitg (original Windows implementation)

## License

This project maintains the same BSD-style license as the Go programming language. See [LICENSE](./LICENSE) for details.
