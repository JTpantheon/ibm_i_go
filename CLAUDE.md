# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

A **full fork of the Go toolchain source tree** (Go 1.27.4, see `VERSION`), not a Go module or application. Its only reason to exist is a small set of patches that let a host machine cross-compile Go programs for **AIX PPC64 / IBM i 7.4 and 7.5 (PASE)**. Everything else in `src/`, `lib/`, `api/`, `test/`, `doc/`, `misc/` is upstream Go — treat it as vendored third-party code and don't refactor it.

Upstream base branch is `release-branch.go1.27` (`codereview.cfg`). Original lineage: onlysumitg/win_ibmigo → this fork.

**The fork is host-agnostic despite the "win_" name.** `git diff` against pristine `go1.27.4` touches exactly 4 files (below) and every change is gated on the *target* (`GOOS == "aix"`, `goos.IsAix`) — there is no host-Windows-specific code anywhere. Linux and macOS build it with `src/make.bash` (or the `build-linux.sh` wrapper) and produce an equivalent `aix/ppc64` cross-compiler. Verified: a Linux-built toolchain emits 64-bit XCOFF binaries whose `runtime.mallocinit` disassembly contains `MOVD $7,R5; RLDICR R5,$56` (the patched `0x7<<56`), where a stock toolchain emits `MOVD $5,R5; RLDICR R5,$57` (`0xa<<56`). Docs still carry Windows-first phrasing in places; that is wording, not a constraint.

## The patch set (the actual content of this repo)

**4 files, 8 changes.** Verify with `bash test-aix-patches.sh .` (9 assertions on this branch; all pass on a clean checkout). Apply with `./apply-ibmi-patches.sh`.

Two independent groups:

**1. Runtime memory addressing — IBM i reserves the `0xA` high-address range, so Go's heap must live in `0x7`.** All three must agree or AIX binaries fault at runtime with "invalid memory address":
- `src/runtime/tagptr_64bit.go:80` — tagged-pointer unpack, `0xa<<56` → `0x7<<56` (reads `tp >> tagBits << tagAlignBits` here; `tp >> aixTagBits << 3` in Go 1.24)
- `src/runtime/malloc.go:314` — `arenaBaseOffset` AIX term, `0x0a00…` → `0x0700…`
- `src/runtime/malloc.go:631` — arena hint scan, `0xa0<<52` → `0x70<<52`
- `src/runtime/malloc.go:355` — **Go 1.26+**: `randomizeHeapBase` gains `&& goos.IsAix == 0`. Upstream added `case randomizeHeapBase:` to `mallocinit`'s hint switch *ahead of* `case GOOS == "aix":`, and `RandomizedHeapBase64` is on by default in 1.26's baseline, so on aix/ppc64 the constant folds to true and the AIX case becomes dead code — the heap then lands below 2^47 instead of `0x07…`, which IBM i does not permit and which breaks the `0x7<<56` unpack in `tagptr_64bit.go`. Confirmed by disassembly: without this, `malloc.go:631` is absent from `runtime.mallocinit` entirely.

**2. `cmd/dist` build serialization + IBM i filesystem workarounds:**
- `src/cmd/dist/build.go:1752` — unconditional `goCmd = append(goCmd, "-p=1")` added just after the plan9/vx32 block
- `src/cmd/dist/util.go:124` — `maxbg = 4` → `maxbg = 1`
- `src/cmd/dist/util.go` `xmkdir` / `xmkdirall` — 11 extra bare `os.Mkdir`/`os.MkdirAll` calls appended to each (12 total per function)

Group 2 makes toolchain builds noticeably slower but has no effect on emitted binaries.

### Things that will bite you when touching the patches

- **The mkdir "retries" are dead code as written**: the first call already `fatalf`s on error, so the 11 repeats only ever run after a success. They are kept verbatim because `test-aix-patches.sh` asserts `>5` occurrences of each literal `os.Mkdir(p, 0777)` / `os.MkdirAll(p, 0777)`. Don't "fix" them into a real retry loop without updating the test script.
- **The `-p=1` comment text is load-bearing**: the test script greps `goCmd.*append.*"-p=1".*ibmi`. The in-tree comment is `// ibmi sumit` and matches; the wording suggested in `AIX_PATCHES_GO_1.24_1.25.md` / `PATCH_CHECKLIST.md` (`// Force single-threaded builds for IBM i`) also contains "IBM i" but with a space and different case — verify with the script after any edit rather than trusting the docs.
- **Docs describe several Go versions at once.** `AIX_PATCHES_GO_1.24_1.25.md` and `PATCH_CHECKLIST.md` are written against 1.24.10/1.25.4 line numbers, and `SUMMARY.md`/`VERIFICATION_REPORT.md` are older write-ups. The checked-out tree is whatever `VERSION` says. Prefer `VERSION` + `test-aix-patches.sh` output over prose when they disagree.
- **Rebasing onto a newer upstream release**: fetch the tag from `golang/go`, replace the Go-owned paths (`api doc lib misc src test VERSION go.env codereview.cfg LICENSE PATENTS SECURITY.md CONTRIBUTING.md .gitattributes .gitignore`) wholesale, keep the fork-owned docs/scripts, then run `./apply-ibmi-patches.sh`. Do **not** take upstream's `.github/` — it carries the Go project's own issue templates and proposal forms, which are wrong for this fork.
- **The patch sites move between releases.** In Go 1.24 the tagptr AIX branch reads `tp >> aixTagBits << 3`; in 1.25–1.27 it reads `tp >> tagBits << tagAlignBits`. Only the trailing `0xa<<56` is the patch, which is why `apply-ibmi-patches.sh` anchors on the constant, not on line numbers or surrounding syntax. `malloc.go` line numbers also drift (539 → 541 → 631 → 631 across 1.24/1.25/1.26/1.27).
- **Bootstrap floor rises with each release**: 1.24 and 1.25 need Go ≥ 1.22.6, but **1.26 and 1.27 need Go ≥ 1.24.6** (`bootgo=` in `src/make.bash`). A toolchain built from the `go1.24` branch of this repo works as the bootstrap for `go1.26` and `go1.27`.
- A toolchain built from this tree should only be used for `GOOS=aix GOARCH=ppc64` targets.

## Commands

Bootstrap requires an existing Go ≥ **1.24.6** on this branch (`GOROOT_BOOTSTRAP`; see `bootgo=` in `src/make.bash`). A toolchain built from the `go1.24` branch of this repo works.

```bash
# Apply the 7 IBM i patches to a tree (idempotent; anchors on code, not line numbers)
./apply-ibmi-patches.sh               # or: ./apply-ibmi-patches.sh /path/to/other/go-source

# Verify the AIX patches are intact (fast, no build required)
bash test-aix-patches.sh .            # or: ./test-aix-patches.sh /path/to/other/go-source

# Build the toolchain
./build-linux.sh                      # verify patches + make.bash, prints next steps
cd src && ./make.bash                 # Unix;  Windows: call make.bat
cd src && ./all.bash                  # build + full test suite (Windows: all.bat)
cd src && ./run.bash                  # tests only, against an already-built toolchain

# Use the freshly built toolchain (bin/go, not the system go)
export GOROOT=$PWD && export PATH=$GOROOT/bin:$PATH
```

A full `make.bash` takes roughly 10-15 minutes here — `maxbg = 1` plus `-p=1` serializes it. Don't run two builds concurrently: the second one replaces `pkg/tool/<host>/compile` mid-flight and the first fails with `compile: version "goX" does not match go tool version "goY"`.

Running tests (always with `bin/go` from this tree, so the patched runtime is what's under test):

```bash
./bin/go test runtime                         # one stdlib package
./bin/go test -run TestLfstack runtime        # one test
./bin/go test -short std cmd                  # quick sweep of stdlib + commands
./bin/go tool dist test -run go_test:runtime  # a single dist-test bucket
./bin/go tool dist test -list                 # list dist-test bucket names
./bin/go vet runtime                          # vet a package
```

Cross-compile check for the actual target:

```bash
GOOS=aix GOARCH=ppc64 CGO_ENABLED=0 ./bin/go build -o hello ./path/to/main.go
file hello                                    # => 64-bit XCOFF executable or object module

# Confirm the group-1 patch is actually in the emitted code
./bin/go tool objdump -s runtime.mallocinit hello | grep malloc.go:631
#   patched: MOVD $7,R5 ; RLDICR R5,$56   (0x7<<56)
#   stock:   MOVD $5,R5 ; RLDICR R5,$57   (0xa<<56)
```

That objdump check is the only host-side validation of the group-1 patches that means anything — passing `run.bash` on Linux/Windows exercises the host runtime, not the AIX one. Whether the addresses are *correct* for a given IBM i box can still only be settled by running the binary there.

## Documentation map

`AIX_PATCHES_GO_1.24_1.25.md` is the canonical technical description of the patches (including 1.25.4 line numbers). `PATCH_CHECKLIST.md` is the step-by-step application procedure for a fresh upstream tree. `QUICK_START.md` covers build/prereqs/cross-compile and common failure modes. `IBM_I_7.5_COMPATIBILITY.md`, `VERIFICATION_REPORT.md`, and `SUMMARY.md` are analysis write-ups; keep patch facts in the first two and avoid duplicating them further.

`CONTRIBUTING.md`, `SECURITY.md`, `PATENTS`, and `LICENSE` are upstream Go's and point at the Go project — they do not describe this fork's workflow.
