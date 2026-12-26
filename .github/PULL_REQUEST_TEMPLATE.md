<!-- Short and plain, a few lines. No section headers. -->
<!-- State what macOS version and arch you tested on, or what was not manually tested. -->
<!-- Attach before and after screenshots for visual changes. -->

- [ ] `make clean && make all` passes with no new warnings
- [ ] `codesign --verify --deep --strict byper.app` passes
- [ ] `./bin/byper --help | grep -q 'Usage:'` passes
- [ ] Checked for em dashes, en dashes, and emoji (CI rejects them)
