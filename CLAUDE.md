# lint-image

Public container image with the language-independent linters, the Personal Vale style,
`lint-repo` and `lint-text` (README). Own repo: the personal rules and templates apply.

## Layout

| Path | Holds |
|---|---|
| `Dockerfile` | the image; upstream tool images pinned by digest, task by ARG |
| `bin/` | `lint-repo`, `lint-text`, copied to `/usr/local/bin` |
| `config/` | image defaults in `$XDG_CONFIG_HOME` (`/usr/local/etc/lint`): Vale, yamllint, markdownlint, actionlint |
| `vale/styles/` | the Personal style and vocabulary (`$XDG_DATA_HOME/vale/styles`) |
| `package.json`, `package-lock.json` | markdownlint-cli2, Renovate (config validator) |
| `pyproject.toml`, `uv.lock` | yamllint |
| `tests/run.sh` | fixture repos built at run time; runs inside the image |
| `.github/rulesets/` | rulesets of this repo (applied) |

## Conventions

- Source of truth for the Personal Vale style, its vocabulary, `lint-text` and the
  default linter configs. The vocabulary holds technical terms only: public repo, no
  names of people or private projects; a repo's own words go into its own vocabulary.
- No non-ASCII characters anywhere but Markdown, also not in tests: fixtures write such
  characters with `printf` escapes.
- `npm ci --ignore-scripts`: no install scripts in the image. Renovate's optional RE2
  module is not built (`RENOVATE_X_IGNORE_RE2`).
- A new check in `lint-repo` gets a fixture in `tests/run.sh` (it must fail exactly that
  check) and a row in the README table.
- Releases: every push to `main` publishes `:main` and `:sha-<commit>`; consumers pin the
  digest. No version tags.
- Merges: merge commits only, at most 10 tidy commits per PR (`tools/check-commits.sh`),
  signed commits required.
