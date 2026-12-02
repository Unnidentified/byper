## Summary

<!-- Describe what this PR changes and why. -->

## Verification

- [ ] `make clean && make all` passes with no new warnings
- [ ] `codesign --verify --deep --strict byper.app` passes
- [ ] `./bin/byper --help | grep -q 'Usage:'` passes
- [ ] Checked for em dashes, en dashes, and emoji (CI rejects them)
- [ ] Tested on Apple Silicon hardware (or stated what was not hardware-tested)
- [ ] Attached before and after screenshots (for UI changes)
