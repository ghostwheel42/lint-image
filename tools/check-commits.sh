#!/usr/bin/env bash

# check-commits.sh checks the commits a pull request adds before they are merged
# (with a merge commit, so they land on main as they are).
#
# Usage: tools/check-commits.sh [<base>]
#   <base>  the branch the PR merges into, default origin/main
#
# Fails when the branch:
#   - adds no commit or more than MAX_COMMITS: tidy it into a few meaningful commits
#   - contains a merge commit: rebase onto the base instead
#   - has a fixup!, squash!, amend! or WIP commit: fold it in with
#     `GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash <base>`
#   - has a subject that is not a Conventional Commit of at most 72 characters
#   - has a commit GitHub does not show as verified (only with GH_TOKEN,
#     GITHUB_REPOSITORY and PR_NUMBER set, as in CI)

set -euo pipefail -o errtrace
shopt -s inherit_errexit # bash 4.4+: Homebrew bash on macOS, ubuntu-latest has bash 5


### INIT

readonly MAX_COMMITS=10
readonly SUBJECT_PATTERN='^(feat|fix|refactor|perf|test|docs|style|chore|ci|build|revert)(\([a-z0-9._/-]+\))?!?: [^ ].*$'
readonly MAX_SUBJECT=72
readonly BASE="${1:-origin/main}"


### FUNCTIONS

# fail records a finding
fail() { # message
    printf 'commits: %s\n' "$1" >&2
    FAILED=1
}

# check_signatures reports the PR's commits that GitHub does not show as verified
check_signatures() {
    local unverified
    unverified="$(gh api --paginate "repos/${GITHUB_REPOSITORY}/pulls/${PR_NUMBER}/commits" \
        --jq '.[] | select(.commit.verification.verified | not)
            | .sha[0:12] + " " + (.commit.message | split("\n")[0])')"
    [[ -z "${unverified}" ]] || fail "not signed or not verified by GitHub:
${unverified}"
}


### MAIN

FAILED=0
git rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null || {
    printf 'commits: unknown base %s\n' "${BASE}" >&2
    exit 1
}

count="$(git rev-list --count "${BASE}..HEAD")"
((count > 0)) || fail "the branch adds no commit to ${BASE}"
((count <= MAX_COMMITS)) ||
    fail "${count} commits, at most ${MAX_COMMITS}: tidy them into meaningful commits"

merges="$(git rev-list --merges "${BASE}..HEAD")"
[[ -z "${merges}" ]] || fail "merge commits in the branch: rebase onto ${BASE} instead"

subjects="$(git log --format='%h %s' "${BASE}..HEAD")"
while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    subject="${line#* }"
    case "${subject}" in
        fixup!* | squash!* | amend!* | WIP* | wip*)
            fail "${line}: fold it in with GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash ${BASE}"
            continue
            ;;
        *) ;;
    esac
    [[ "${subject}" =~ ${SUBJECT_PATTERN} ]] || fail "${line}: not a Conventional Commit subject"
    ((${#subject} <= MAX_SUBJECT)) || fail "${line}: subject longer than ${MAX_SUBJECT}"
done <<<"${subjects}"

if [[ -n "${GH_TOKEN:-}" && -n "${GITHUB_REPOSITORY:-}" && -n "${PR_NUMBER:-}" ]]; then
    check_signatures
else
    printf 'commits: signatures not checked (needs GH_TOKEN, GITHUB_REPOSITORY, PR_NUMBER)\n' >&2
fi

((FAILED == 0)) || exit 1
printf 'commits: %s commit(s) on top of %s look fine\n' "${count}" "${BASE}"
