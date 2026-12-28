# Security policy

The images run other projects' builds, so a way to change what is published in
them, or a tool taken from an unexpected place, is a security issue.

## Reporting a vulnerability

Report it privately through
[GitHub private vulnerability reporting](https://github.com/structured-world/ci-images/security/advisories/new),
not in a public issue.

You will get an answer within a few days.

A vulnerability in a packaged tool or system library is fixed upstream; the
images are rebuilt with new releases automatically, and at least weekly.

## Supported versions

The `stable` tag of `rust-ci`, and the `rust-browsers-ci` tags of the last three
Playwright minor releases.
