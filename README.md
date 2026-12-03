# The Go
A Go distribution with fixes for AIX PPC64 (AIX on Power Systems) cross compilation.

**Current Version: Go 1.25.14** (with AIX PPC64 patches applied)

**Target Platform:** IBM i 7.4, 7.5 and AIX on Power Systems (PASE environment)

**Build Hosts:** Windows **and Linux** (also macOS). The patches are gated on the
*target* (`GOOS == "aix"`), not on the build host, so the same tree produces an
identical `aix/ppc64` cross-compiler on any host Go supports.

| Host | Build the toolchain |
|------|---------------------|
| Windows | `cd src && make.bat` |
| Linux / macOS | `./build-linux.sh` (or `cd src && ./make.bash`) |

**Branch layout:** one branch per Go release line — `go1.24`, `go1.25`, `go1.26`, `go1.27` —
each carrying the same seven IBM i patches on top of that line's latest upstream
patch release. `./apply-ibmi-patches.sh` re-applies them to any Go source tree and
`./test-aix-patches.sh` verifies the result.

**Other Supported Versions:**
- Go 1.20.5 (see branch: main or tags)
- Go 1.25.4 (patches documented - see `AIX_PATCHES_GO_1.24_1.25.md`)

📄 **See `VERIFICATION_REPORT.md` for detailed analysis and `QUICK_START.md` for build instructions**

# The Go Programming Language

Go is an open source programming language that makes it easy to build simple,
reliable, and efficient software.

![Gopher image](https://golang.org/doc/gopher/fiveyears.jpg)
*Gopher image by [Renee French][rf], licensed under [Creative Commons 4.0 Attributions license][cc4-by].*

Our canonical Git repository is located at https://go.googlesource.com/go.
There is a mirror of the repository at https://github.com/golang/go.

Unless otherwise noted, the Go source files are distributed under the
BSD-style license found in the LICENSE file.

### Download and Install

#### Binary Distributions

Official binary distributions are available at https://go.dev/dl/.

After downloading a binary release, visit https://go.dev/doc/install
for installation instructions.

#### Install From Source

If a binary distribution is not available for your combination of
operating system and architecture, visit
https://go.dev/doc/install/source
for source installation instructions.

### Contributing

Go is the work of thousands of contributors. We appreciate your help!

To contribute, please read the contribution guidelines at https://go.dev/doc/contribute.

Note that the Go project uses the issue tracker for bug reports and
proposals only. See https://go.dev/wiki/Questions for a list of
places to ask questions about the Go language.

[rf]: https://reneefrench.blogspot.com/
[cc4-by]: https://creativecommons.org/licenses/by/4.0/
