#!/usr/bin/env bash

# release.sh releases the image of a main commit under a version tag: it waits for the
# multi-arch image CI builds for the tagged commit, tags it v1.2.3, and also v1.2 and v1
# when it is the newest release and no pre-release, then creates the GitHub release with
# generated notes.
#
# Usage: tools/release.sh <tag>
#   Runs in the release workflow: needs IMAGE, a docker login to ghcr.io, GH_TOKEN and a
#   checkout with all tags and origin/main.

set -euo pipefail -o errtrace
shopt -s inherit_errexit # bash 4.4+: Homebrew bash on macOS, ubuntu-26.04 has bash 5


### INIT

readonly TAG_PATTERN='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$'
# CI on main builds and publishes the image in about five minutes
readonly WAIT_SECONDS=1200
readonly POLL_SECONDS=30


### FUNCTIONS

# die prints an error and exits
die() { # message
    printf 'release: %s\n' "$1" >&2
    exit 1
}

# version_tags prints the release tags on origin/main, newest first; with "final" no
# pre-releases
version_tags() { # [final]
    local list tag
    list="$(git tag --list 'v*' --merged origin/main --sort=-version:refname)"
    while IFS= read -r tag; do
        [[ "${tag}" =~ ${TAG_PATTERN} ]] || continue
        [[ "${1:-}" != final || -z "${BASH_REMATCH[4]}" ]] || continue
        printf '%s\n' "${tag}"
    done <<<"${list}"
}

# previous_tag prints the release tag before the given one, if any
previous_tag() { # tag
    local list tags i
    list="$(version_tags)"
    mapfile -t tags <<<"${list}"
    for i in "${!tags[@]}"; do
        [[ "${tags[i]}" == "$1" ]] || continue
        printf '%s\n' "${tags[i + 1]:-}"
        return
    done
}

# wait_for_image waits until the image exists in the registry
wait_for_image() { # image
    local waited=0
    until docker buildx imagetools inspect "$1" >/dev/null 2>&1; do
        ((waited < WAIT_SECONDS)) ||
            die "$1: not there after ${WAIT_SECONDS}s; re-run this job once CI on main passed"
        printf 'release: waiting for %s\n' "$1" >&2
        sleep "${POLL_SECONDS}"
        waited=$((waited + POLL_SECONDS))
    done
}


### MAIN

(($# == 1)) || die "usage: tools/release.sh <tag>"
readonly TAG="$1"
[[ "${TAG}" =~ ${TAG_PATTERN} ]] || die "${TAG}: not a version tag v<major>.<minor>.<patch>"
readonly MAJOR="${BASH_REMATCH[1]}" MINOR="${BASH_REMATCH[2]}" PRE="${BASH_REMATCH[4]}"
: "${IMAGE:?}"

git merge-base --is-ancestor "${TAG}^{commit}" origin/main ||
    die "${TAG}: the tagged commit is not on origin/main"
commit="$(git rev-parse "${TAG}^{commit}")"
source="${IMAGE}:sha-${commit::12}"
wait_for_image "${source}"

tags=(--tag "${IMAGE}:${TAG}")
newest="$(version_tags final | head -n 1)"
if [[ -z "${PRE}" && "${newest}" == "${TAG}" ]]; then
    tags+=(--tag "${IMAGE}:v${MAJOR}.${MINOR}" --tag "${IMAGE}:v${MAJOR}")
fi
docker buildx imagetools create "${tags[@]}" "${source}"

args=(--verify-tag --title "${TAG}" --generate-notes)
start="$(previous_tag "${TAG}")"
[[ -z "${start}" ]] || args+=(--notes-start-tag "${start}")
[[ -z "${PRE}" ]] || args+=(--prerelease)
gh release create "${TAG}" "${args[@]}"
