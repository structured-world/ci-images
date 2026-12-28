#!/usr/bin/env bash
# Plans a release without a network: a git_only project that depends on a
# crate in a submodule gets a fix after its first release. Runs in a
# throwaway container, whose Git configuration it changes.
set -euo pipefail

work=$(mktemp -d)
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main
# The submodule is a local directory, which Git refuses by default.
git config --global protocol.file.allow always
export CARGO_NET_OFFLINE=true

cargo new --quiet --lib --vcs none "$work/dep"
git -C "$work/dep" init --quiet
git -C "$work/dep" add -A
git -C "$work/dep" commit --quiet -m 'feat: first version'

cargo new --quiet --lib --vcs none "$work/app"
cd "$work/app"
git init --quiet
git submodule --quiet add "$work/dep" vendor/dep
echo 'dep = { path = "vendor/dep" }' >>Cargo.toml
cat >release-plz.toml <<'TOML'
[workspace]
git_only = true
publish = false
semver_check = false

# Loops, conditions and filters: a template parser that misjudges the stack of
# the C library fails on them.
[changelog]
body = """

## v{{ version }} - {{ timestamp | date(format="%Y-%m-%d") }}
{% for group, commits in commits | group_by(attribute="group") %}
### {{ group | upper_first }}

{% for commit in commits %}
{%- if commit.scope -%}
- *({{ commit.scope }})* {% if commit.breaking %}[**breaking**] {% endif %}{{ commit.message }}
{% else -%}
- {% if commit.breaking %}[**breaking**] {% endif %}{{ commit.message }}
{% endif -%}
{% endfor -%}
{% endfor %}"""
commit_parsers = [
    { message = "^feat", group = "added" },
    { message = "^fix", group = "fixed" },
]
TOML
cargo generate-lockfile
git add -A
git commit --quiet -m 'feat: first version'
git tag v0.1.0
echo '// fixed' >>src/lib.rs
git commit --quiet -am 'fix(core): keep the last entry'

release-plz update

grep -qx 'version = "0.1.1"' Cargo.toml
grep -q '^## v0.1.1 - 20' CHANGELOG.md
grep -qx '### Fixed' CHANGELOG.md
grep -qxF -- '- *(core)* keep the last entry' CHANGELOG.md
echo "planned 0.1.1 with $(release-plz --version), $(cargo --version)"
