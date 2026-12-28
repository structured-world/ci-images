# Contributing to ci-images

A tool belongs in an image when several projects install it in CI. Say in the
issue or pull request which ones.

## Checks

```bash
node --test scripts/plan.test.ts
shellcheck scripts/*.sh test/*.sh
node scripts/plan.ts --all        # what would be built, and from what
scripts/check.sh <image> [<Playwright release>]
```

A pull request builds and checks every image and publishes none. A new tool
comes with a line in `test/rust.sh` or `test/browsers.mjs` that uses it.

## Pull requests

Write the title in the [Conventional Commits](https://www.conventionalcommits.org/)
form; pull requests are squash-merged, so the title becomes the commit on
`main`.

## Contributor License Agreement (CLA)

Before a first pull request can be merged, you sign the Structured World
Contributor License Agreement once, at <https://sw.foundation/cla>. It covers
every repository of the organisation and takes a minute: sign in with GitHub,
confirm your e-mail address, sign. The `CLA` status on your pull request then
turns green by itself.

You keep the copyright in your contribution. If you contribute as part of your
job, your employer may also need to sign the corporate agreement; the page
above explains when.

## Security

See [SECURITY.md](SECURITY.md).
