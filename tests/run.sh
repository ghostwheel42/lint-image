#!/usr/bin/env bash

# shellcheck disable=2016 # fixture scripts are written verbatim, $1 must not expand

# run.sh tests lint-repo and lint-text inside the image: a repo with one finding per
# check must fail exactly those checks, a clean repo must pass all of them.
#
# Usage: tests/run.sh   (in the image: `task test`)

set -euo pipefail -o errtrace
shopt -s inherit_errexit


### INIT

failed=0
work="$(mktemp -d)"
readonly work
trap 'rm -rf "${work}"' EXIT


### FUNCTIONS

# new_repo creates an empty git repo work/<name>.
new_repo() { # name
    git init -q "${work}/$1"
}

# put writes stdin to a file of repo work/<name>, creating its directories.
put() { # name path
    mkdir -p "$(dirname "${work}/$1/$2")"
    cat >"${work}/$1/$2"
}

# expect runs lint-repo in repo work/<name> and compares its exit code and the set of
# failed checks with the expected ones.
expect() { # name rc check...
    local name="$1" want_rc="$2" rc=0 got want
    shift 2
    (cd "${work}/${name}" && lint-repo) >"${work}/${name}.log" 2>&1 || rc=$?
    got="$(sed -n 's/^lint: \(.*\) FAILED$/\1/p' "${work}/${name}.log" | sort | paste -sd, -)"
    want="$(printf '%s\n' "$@" | sort | paste -sd, -)"
    if [[ "${rc}" -eq "${want_rc}" && "${got}" == "${want}" ]]; then
        printf 'ok   %s\n' "${name}"
        return 0
    fi
    printf 'FAIL %s: exit %s (want %s), failed [%s] (want [%s])\n' \
        "${name}" "${rc}" "${want_rc}" "${got}" "${want}"
    sed 's/^/     /' "${work}/${name}.log"
    failed=1
}

# expect_log checks that the log of the last lint-repo run in repo work/<name> does or
# does not (!) match an extended regex.
expect_log() { # name [!] regex
    local name="$1" negate=0
    shift
    [[ "$1" != "!" ]] || { negate=1; shift; }
    if grep -Eq -- "$1" "${work}/${name}.log"; then
        (( negate == 0 )) && return 0
    else
        (( negate == 1 )) && return 0
    fi
    printf 'FAIL %s: log %s "%s"\n' "${name}" "$( (( negate )) && echo matches || echo lacks)" "$1"
    sed 's/^/     /' "${work}/${name}.log"
    failed=1
}

# repo_vocabulary gives repo work/<name> a .vale.ini with its own vocabulary.
repo_vocabulary() { # name word
    printf 'StylesPath = .vale/styles\nVocab = Project\n' | put "$1" .vale.ini
    printf '%s\n' "$2" | put "$1" .vale/styles/config/vocabularies/Project/accept.txt
}


### MAIN

# clean: every check runs and passes; the repo vocabulary adds to the Personal one,
# license texts and marked lines may hold non-ASCII characters
new_repo clean
repo_vocabulary clean Quuxly
printf '# Clean\n\nQuuxly is a word of this repo, golangci a word of the image.\n' |
    put clean README.md
printf 'Copyright \xc2\xa9 nobody\n' | put clean LICENSE
printf 'name = caf\xc3\xa9 # lint-text: allow\n' | put clean allowed.txt
printf -- '---\nkey: value\n' | put clean config.yaml
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${1:-}"\n' | put clean run.sh
printf 'FROM debian:bookworm-slim\nCMD ["true"]\n' | put clean Dockerfile
put clean .github/workflows/ci.yml <<'EOF'
---
name: ci
on: push
permissions:
  contents: read
jobs:
  ci:
    # a label newer than actionlint, known through the image default config
    runs-on: ubuntu-26.04
    steps:
      - run: echo ok
EOF
put clean .forgejo/workflows/ci.yml <<'EOF'
---
name: ci
on: push
jobs:
  ci:
    runs-on: docker
    steps:
      - run: echo ok
EOF
printf '{\n  "extends": ["config:recommended"]\n}\n' | put clean renovate.json
expect clean 0

# findings: one per check
new_repo findings
repo_vocabulary findings Quuxly
printf 'name = caf\xc3\xa9\n' | put findings config.txt
printf '#Title\n' | put findings structure.md
printf '# Prose\n\nZorbleck is not a word.\n' | put findings prose.md
printf 'key: value\n' | put findings config.yaml
printf '#!/bin/bash\necho $1\n' | put findings bad.sh
printf 'FROM debian\n' | put findings Dockerfile
put findings .github/workflows/ci.yml <<'EOF'
---
name: ci
on: push
jobs:
  ci:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout
EOF
printf '{\n  "unknownOption": true\n}\n' | put findings renovate.json
expect findings 1 lint-text markdownlint vale yamllint shellcheck hadolint actionlint renovate

# dashes: an em dash in Markdown fails both lint-text and the Personal Vale style, also
# when the repo has its own .vale.ini
new_repo dashes
repo_vocabulary dashes Quuxly
printf '# Dashes\n\nQuuxly \xe2\x80\x94 a clause.\n' | put dashes README.md
expect dashes 1 lint-text vale

# prose modes: report prints Vale's findings as warnings (annotations in Actions) and
# passes, skip does not run Vale, an unknown mode is a usage error
new_repo prose
printf '# Prose\n\nZorbleck is not a word.\n' | put prose README.md
LINT_PROSE=report expect prose 0
expect_log prose '^warning: README.md:3:1: Vale.Spelling .*Zorbleck'
LINT_PROSE=report GITHUB_ACTIONS=true expect prose 0
expect_log prose '^::warning file=README.md,line=3,col=1,title=Vale.Spelling::.*Zorbleck'
LINT_PROSE=skip expect prose 0
expect_log prose ! '^lint: vale'
rc=0
(cd "${work}/prose" && lint-repo --prose=never) >/dev/null 2>&1 || rc=$?
if (( rc == 2 )); then printf 'ok   prose usage\n'; else printf 'FAIL prose usage: exit %s (want 2)\n' "${rc}"; failed=1; fi
(cd "${work}/prose" && LINT_PROSE=report lint-repo --prose=enforce) >/dev/null 2>&1 && rc=0 || rc=$?
if (( rc == 1 )); then printf 'ok   prose option over env\n'; else printf 'FAIL prose option over env: exit %s (want 1)\n' "${rc}"; failed=1; fi

# excluded: .lintignore takes a folder (trailing / or without), a file and a ** glob out
# of every check, also out of lint-text; the rest of the repo is still checked
new_repo excluded
printf '# vendored code\nvendor/\ndata\n\n/test/out.log\n**/*.min.js\n' |
    put excluded .lintignore
printf 'name = caf\xc3\xa9\n' | put excluded vendor/lib/config.txt
printf 'key: value\n' | put excluded vendor/bad.yaml
printf '#!/bin/bash\necho $1\n' | put excluded vendor/bad.sh
printf '#Title\n\nQuuxly \xe2\x80\x94 a clause.\n' | put excluded vendor/README.md
printf 'name = caf\xc3\xa9\n' | put excluded data/exam.txt
printf 'caf\xc3\xa9\n' | put excluded test/out.log
printf 'var a="caf\xc3\xa9";\n' | put excluded web/app.min.js
printf '# Excluded\n\nOnly this file is checked.\n' | put excluded README.md
expect excluded 0
expect_log excluded '^lint: skipping \.lintignore: vendor/\*\* data test/out\.log \*\*/\*\.min\.js$'
printf 'caf\xc3\xa9\n' | put excluded test/kept.txt
expect excluded 1 lint-text
expect_log excluded '^test/kept\.txt:1:'

# a negation in .lintignore is a usage error
new_repo negation
printf 'vendor/\n!vendor/keep.txt\n' | put negation .lintignore
printf '# Negation\n' | put negation README.md
expect negation 2
expect_log negation 'negation is not supported: !vendor/keep\.txt'

exit "${failed}"
