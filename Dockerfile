# Lint image: the language-independent linters with the Personal Vale style and the
# lint-repo and lint-text checks. Every base image and tool is pinned; Renovate proposes
# updates after a seven-day cooldown.

# single static binaries, copied from their upstream images
FROM koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149 AS shellcheck
FROM hadolint/hadolint:v2.16.1@sha256:e34c5043282e5d76212d5aff8e0cf002fb9348d6ccf19bd487b4a4675a16ff6d AS hadolint
FROM mvdan/shfmt:v3.15.0@sha256:4c931dbe323812524e4ca7bd8d845eca0733067ad89123d518d2a4aa5c886a25 AS shfmt
FROM jdkato/vale:v3.32.0@sha256:2a88cb876a0713fbf4be3973285ef213360dbc8d8605414a8c83f06b6ce01d1b AS vale
FROM rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667 AS actionlint
FROM ghcr.io/astral-sh/uv:0.13.15@sha256:9e1afff0fa28872489c48436636abdb8b81f1a7cb4ad2052e73cb28b834f0027 AS uv

FROM node:26.15.0-bookworm-slim@sha256:4a5807762790d6e489c993634938788d597859e636be4c5219f4f3690119ba2f

LABEL org.opencontainers.image.source="https://github.com/ghostwheel42/lint-image" \
      org.opencontainers.image.description="Language-independent linters with the Personal Vale style and lint-repo" \
      org.opencontainers.image.licenses="MIT"

# XDG dirs hold the image defaults: Vale and yamllint read their global config there
ENV XDG_CONFIG_HOME=/usr/local/etc/lint \
    XDG_DATA_HOME=/usr/local/share/lint \
    PATH=/opt/lint/node/node_modules/.bin:/opt/lint/python/bin:${PATH} \
    # Renovate's optional RE2 module is not built (no install scripts); validation
    # uses JavaScript regexes without the warning
    RENOVATE_X_IGNORE_RE2=true

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ENV DEBIAN_FRONTEND=noninteractive

# safe.directory: CI checkouts belong to another user than the job; the container is
# throwaway
# hadolint ignore=DL3008 # distribution packages follow the base image
RUN set -eux \
  ; apt-get update \
  ; apt-get install -y --no-install-recommends ca-certificates curl git python3 \
  ; rm -rf /var/lib/apt/lists/* \
  ; git config --system --add safe.directory '*'

ARG TARGETARCH
# renovate: datasource=github-releases depName=go-task/task
ARG TASK_VERSION=v3.55.0
RUN set -eux \
  ; curl -fsSL "https://github.com/go-task/task/releases/download/${TASK_VERSION}/task_linux_${TARGETARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin task

COPY --from=shellcheck /bin/shellcheck /usr/local/bin/
COPY --from=hadolint /bin/hadolint /usr/local/bin/
COPY --from=shfmt /bin/shfmt /usr/local/bin/
COPY --from=vale /bin/vale /usr/local/bin/
COPY --from=actionlint /usr/local/bin/actionlint /usr/local/bin/

WORKDIR /opt/lint/node
COPY package.json package-lock.json .npmrc ./
# no install scripts: the linters need none, and they are the usual way in for malware
RUN set -eux \
  ; npm ci --omit=dev --ignore-scripts --no-audit --no-fund \
  ; npm cache clean --force

# the venv in /opt/lint/python, apart from the project files
WORKDIR /opt/lint/uv
COPY pyproject.toml uv.lock ./
RUN --mount=from=uv,source=/uv,target=/usr/local/bin/uv \
    UV_PROJECT_ENVIRONMENT=/opt/lint/python UV_PYTHON_DOWNLOADS=never UV_NO_CACHE=1 \
    uv sync --locked --no-install-project --python /usr/bin/python3

COPY config/ /usr/local/etc/lint/
COPY vale/ /usr/local/share/lint/vale/
COPY bin/ /usr/local/bin/

WORKDIR /src
CMD ["lint-repo"]
