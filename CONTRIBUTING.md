# Contributing to byper

Thank you for helping improve byper. Please read [docs/handoff.md](docs/handoff.md) and [docs/architecture.md](docs/architecture.md) before modifying code.

## Requirements

- Apple Silicon Mac (`arm64-apple-macos11.0`)
- Xcode Command Line Tools (`clang`, `swiftc`, `lldb`)
- SIP debug restriction relaxed (`csrutil enable --without debug`) for hardware bypass testing

## Building and checking locally

```bash
make clean && make all
test -x bin/byper && test -x byper.app/Contents/MacOS/byper
codesign --verify --deep --strict byper.app
./bin/byper --help | grep -q Usage:
```

To mirror CI's `Security checks` locally (run in `bash` so `$sources` word-splits):

```bash
sources="$(sed -n 's/^SRC = //p' Makefile)"
helper="$(sed -n 's/^HELPER_SRC = //p' Makefile)"
clang --analyze -Xanalyzer -analyzer-output=text -std=c11 -fobjc-arc -target arm64-apple-macos11.0 -Wno-unguarded-availability-new -I src $sources $helper
clang -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -std=c11 -fobjc-arc -target arm64-apple-macos11.0 -Wno-unguarded-availability-new -I src $sources -framework IOKit -framework CoreFoundation -framework Foundation -framework CoreGraphics -o /tmp/byper-asan && /tmp/byper-asan --help >/dev/null
clang -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -std=c11 -target arm64-apple-macos11.0 -Wno-unguarded-availability-new $helper -o /tmp/byper-installer-asan && (/tmp/byper-installer-asan || test "$?" -eq 2)
```

If GitHub's `macos-latest` runners stall or time out, run these checks locally and note the results in the PR instead of waiting on the runner.

Run the dev app directly without overwriting `/Applications/byper.app`:

```bash
./byper.app/Contents/MacOS/byper
```

## Pull requests and commit style

- Branch from `main` using `type/short-description` where `type` is one of `feat`, `fix`, `docs`, `chore`, `ci`, `refactor`, `test`.
- Keep one concern per branch and PR. Squash merge only, with head branches auto-deleted.
- Format commit messages and PR titles as `type: description` (lowercase, no scope, no trailing period, no `(#123)` suffix). GitHub appends ` (#N)` on squash merge.
- Let title lengths vary naturally with the change instead of trimming or padding them to match. Most land between 30 and 55 characters before ` (#N)`, going slightly past that only when genuinely needed, as long as the blue ` (#N)` stays visible in the repo file list and commit list at normal desktop width.
- Keep PR descriptions short and plain, a few lines, with no section headers. State what changed and what macOS version and architecture you tested on, or what was not manually tested. Attach before and after screenshots for visual changes.
- Do not use em dashes, en dashes, or emoji in commit messages, docs, comments, or UI strings (CI rejects them).
- Do not add external dependencies or new Swift files without adding them to `SWIFT_SRC` in [Makefile](Makefile).
- In docs, use `1.`, `2.`, `3.` only for ordered steps a person follows (restarting at 1 per list); use bullets for everything else.
- Open a separate GitHub issue for each distinct fix or feature item before implementing it, and link `Fixes #N` in the PR description so landed changes stay tracked for future releases.

## Hard constraints

- Never write to SMC charge keys (`CHBI` writes are rejected by Apple Silicon firmware).
- Never signal `powerd`.
- Never persist a manual charge limit below 100.
- Keep `SUID` boundaries strict and clean up temporary or global system state (such as `byp_lid_sleep_owned`) properly.
