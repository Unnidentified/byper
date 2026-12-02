# Contributing to byper

Thank you for helping improve byper. Please read [docs/handoff.md](docs/handoff.md) and [docs/architecture.md](docs/architecture.md) before modifying code, and follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## Requirements

- Apple Silicon Mac (`arm64-apple-macos11.0`)
- Xcode Command Line Tools (`clang`, `swiftc`, `lldb`)
- SIP debug restriction relaxed (`csrutil enable --without debug`) for hardware bypass testing

## Building and Checking Locally

```bash
make clean && make all
test -x bin/byper && test -x byper.app/Contents/MacOS/byper
codesign --verify --deep --strict byper.app
./bin/byper --help | grep -q Usage:
```

Run the dev app directly without overwriting `/Applications/byper.app`:

```bash
./byper.app/Contents/MacOS/byper
```

## Pull Requests and Commit Style

- Branch from `main` using `type/short-description` where `type` is one of `feat`, `fix`, `docs`, `chore`, `ci`, `refactor`.
- Keep one concern per branch and PR.
- Format commit messages and PR titles as `type: description` (lowercase, no scope, no trailing period, no `(#123)` suffix). GitHub appends the PR number on squash merge.
- Do not use em dashes, en dashes, or emoji in commit messages, docs, comments, or UI strings (CI rejects them).
- Do not add external dependencies or new Swift files without adding them to `SWIFT_SRC` in [Makefile](Makefile).
- For visual changes, include before and after screenshots in the PR description.
- For changes touching the bypass engine or SMC/IOKit paths, state what hardware and macOS version you tested on.

## Hard Constraints

- Never write to SMC charge keys (`CHBI` writes are rejected by Apple Silicon firmware).
- Never signal `powerd`.
- Never persist a manual charge limit below 100.
- Keep `SUID` boundaries strict and clean up temporary or global system state (such as `byp_lid_sleep_owned`) properly.
