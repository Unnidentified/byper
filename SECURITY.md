# Security Policy

## Supported Versions

Security fixes are released on the latest `3.2.x` version on `main`.

| Version | Supported |
|---|---|
| `3.2.x` | Yes |
| `< 3.2.0` | No |

## Privilege Model and Trust Boundaries

`byper` installs a SUID-root CLI binary (`/usr/local/bin/byper` and `byper.app/Contents/Resources/byper`, owned by `root:wheel` with mode `4755`) because attaching `lldb` to `PowerUIAgent` and toggling `pmset -a disablesleep` require root privileges.

Because of this SUID boundary, security-sensitive areas include:

- Argument parsing, environment sanitization, and `PATH` / helper resolution in the CLI and installer helper
- Temporary lldb batch script handling in `/tmp` and lock file synchronization
- User preference domain resolution (`prefs_resolve`) across `SUDO_USER`, invoking UID, and console user
- Package preinstall, postinstall, and uninstall scripts

## Reporting a Vulnerability

Please do not open a public GitHub issue for security vulnerabilities, privilege escalation bugs, or unsafe root execution paths.

Instead, report vulnerabilities privately through [GitHub Security Advisories](https://github.com/Unnidentified/byper/security/advisories/new) on this repository. Include:

- A description of the issue and affected component or file
- Steps or a minimal proof of concept to reproduce
- Your macOS version and Apple Silicon model

You should expect an initial response acknowledging receipt, followed by investigation and a coordinated fix in a new release.
