# lint-image

[![CI](https://github.com/ghostwheel42/lint-image/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ghostwheel42/lint-image/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ghostwheel42/lint-image?sort=semver)](https://github.com/ghostwheel42/lint-image/releases)
[![License](https://img.shields.io/github/license/ghostwheel42/lint-image)](LICENSE)
[![Image](https://img.shields.io/badge/image-ghcr.io%2Fghostwheel42%2Flint--image-blue)](https://github.com/ghostwheel42/lint-image/pkgs/container/lint-image)

A container image with the language-independent linters of my projects, the Personal
Vale style and `lint-repo`, which runs them all on a git repo. CI on GitHub and Forgejo
and local runs use the same image, so all three apply the same checks at the same versions.

```sh
docker run --rm -v "$PWD:/src" ghcr.io/ghostwheel42/lint-image:main
```

Images, for `linux/amd64` and `linux/arm64`: releases
`ghcr.io/ghostwheel42/lint-image:v1.2.3` (also `:v1.2` and `:v1` for the newest),
`:main` (latest `main`) and `:sha-<commit>`. Pin a release with its digest
(`:v1.2.3@sha256:<digest>`); Renovate proposes new releases and keeps the digest current.

## What `lint-repo` checks

Every file git tracks or would add, in the repo of the working directory, except the
paths in its `.lintignore` (see [Configuration](#configuration)):

| Check | Tool | Files |
|---|---|---|
| Text hygiene | `lint-text` | code and config ASCII only, comments included; no em or en dash in Markdown |
| Markdown structure | markdownlint-cli2 | `*.md` |
| Prose | Vale with the Personal style | `*.md` |
| YAML | yamllint (strict) | `*.yml`, `*.yaml`, `.yamllint` |
| Shell | shellcheck with all optional checks | `*.sh`, `*.bash`, bash or sh shebang |
| Dockerfiles | hadolint | `Dockerfile*`, `Containerfile*`, `*.Dockerfile` |
| CI workflows | actionlint | `.github/workflows/`, `.forgejo/workflows/` (runner labels not checked) |
| Renovate | renovate-config-validator (strict, repo config) | `renovate.json`, `renovate.json5` |

All checks run; the exit code is 1 when any failed. Also in the image: shfmt, task, git,
node, python3.

`lint-text` rules out homoglyphs and copy-paste artifacts. License files (`LICENSE*`)
are exempt; a line that needs such a character on purpose carries `lint-text: allow`.

## Configuration

`.lintignore` at the repo root takes paths out of every check, `lint-text` included:
vendored code, generated files, data in another language. One path or glob per line,
relative to the root; a trailing `/` (or a plain folder name) covers the whole folder,
`*` and `?` match within a path segment, `**` across segments. Blank lines and `#`
comments are skipped; negation (`!`) is not supported and fails the run. `lint-repo`
names the excluded paths at the start of its output.

```gitignore
# .lintignore
vendor/
exams/
test/jsdom.log
**/*.min.js
```

A repo's own config wins: `.markdownlint*`, `.yamllint*`, `.hadolint.yaml`,
`.github/actionlint.yaml`. Without one, the image defaults in
[`config/`](config/) apply: 90 columns for Markdown (tables exempt) and YAML; for
actionlint, the GitHub runner labels newer than its release (`ubuntu-26.04`).

Vale merges a repo's `.vale.ini` on top of the image config, so a repo adds its own
words without losing the Personal style and vocabulary:

```ini
# .vale.ini
StylesPath = .vale/styles
Vocab = Project
```

with the words in `.vale/styles/config/vocabularies/Project/accept.txt`.

`--prose=<mode>` (or `LINT_PROSE`) sets how Vale counts: `enforce` (default) fails on a
finding, `report` prints findings as warnings (workflow annotations in Actions) and
passes, `skip` leaves Vale out. With `report` for outside contributors, a repo keeps its
wording rules without making them a hurdle for others; the owner fixes the wording in a
follow-up before a release that runs with `enforce`.

## CI

GitHub Actions:

```yaml
jobs:
  lint:
    runs-on: ubuntu-26.04
    container:
      image: ghcr.io/ghostwheel42/lint-image:main@sha256:<digest>
    steps:
      - uses: actions/checkout@<sha> # v7.0.1
      - run: lint-repo
        env:
          # the owner's pull requests and tag runs enforce the prose rules, others report
          LINT_PROSE: >-
            ${{ (github.event.pull_request.user.login == github.repository_owner
            || startsWith(github.ref, 'refs/tags/')) && 'enforce' || 'report' }}
```

Forgejo Actions: the same job with `runs-on:` set to a runner label with Docker.

On `main` after a merge `report` applies, so an outside contribution does not turn
`main` red; a release workflow that calls this job on the tag enforces.

## Development

```sh
task build   # build lint-image:dev for this host's architecture
task lint    # lint this repo with it
task test    # tests/run.sh: one finding per check fails, a clean repo passes
task ci      # lint and test, as CI does
```

CI builds natively on amd64 and arm64, lints and tests, and on `main` pushes the
multi-arch image. Pushing a version tag on a `main` commit releases that commit's
image: `git tag v1.2.3 origin/main && git push origin v1.2.3`; the `release` workflow
(`tools/release.sh`) tags the image and creates the GitHub release with generated notes.
A version tag is never moved or deleted.

Tool versions are pinned in the [`Dockerfile`](Dockerfile) (upstream images by digest),
`package-lock.json` and `uv.lock`; Renovate proposes updates after a seven-day cooldown,
also for transitive dependencies (`.npmrc`, `pyproject.toml`).

## License

[MIT](LICENSE), for the files of this repo. The linters the image runs are
third-party tools under their own licenses.
