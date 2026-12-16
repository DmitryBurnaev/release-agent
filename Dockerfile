ARG PYTHON_IMAGE=python:3.13-alpine3.24

# copy source code
FROM alpine:3.22 AS code-layer
WORKDIR /usr/src

COPY src ./src
COPY alembic.ini .
COPY etc/docker-entrypoint .

# copy source code
FROM ${PYTHON_IMAGE} AS requirements-layer
WORKDIR /usr/src
ARG DEV_DEPS="false"
ARG UV_VERSION=0.9.13

COPY pyproject.toml .
COPY uv.lock .

RUN pip install uv==${UV_VERSION} && \
	  if [ "${DEV_DEPS}" = "true" ]; then \
      uv export --format requirements-txt --frozen --output-file requirements.txt; \
    else \
      uv export --format requirements-txt --frozen --no-dev --output-file requirements.txt; \
    fi


FROM ${PYTHON_IMAGE} AS base
ARG PIP_DEFAULT_TIMEOUT=300
ARG PIP_VERSION=26.3
WORKDIR /app

COPY --from=requirements-layer /usr/src/requirements.txt .

RUN apk add --no-cache --upgrade \
      'busybox>=1.37.0-r32' 'busybox-binsh>=1.37.0-r32' 'ssl_client>=1.37.0-r32' \
      'libcrypto3>=3.5.10-r0' 'libssl3>=3.5.10-r0' 'zlib>=1.4-r0' \
      'sqlite-libs>=3.54.1-r0' && \
    pip install --upgrade pip==${PIP_VERSION} && \
    apk add gcc libc-dev --no-cache --virtual .build-dependencies && \
    pip install --timeout "${PIP_DEFAULT_TIMEOUT}" \
      --no-cache-dir --require-hashes \
      -r requirements.txt && \
    apk del --no-network .build-dependencies

RUN addgroup -S release-agent -g 1007 && \
    adduser -S -G release-agent -u 1007 -H release-agent

USER release-agent

COPY --from=code-layer --chown=release-agent:release-agent /usr/src .

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV PYTHONPATH=/app
ENV APP_PORT=8000

FROM base AS service

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD python -c 'import os, urllib.request; urllib.request.urlopen("http://127.0.0.1:" + os.environ["APP_PORT"] + "/health/", timeout=3).close()' || exit 1

ENTRYPOINT ["/bin/sh", "/app/docker-entrypoint"]

FROM base AS tests

COPY pyproject.toml .

ENTRYPOINT ["/bin/sh", "/app/docker-entrypoint"]
