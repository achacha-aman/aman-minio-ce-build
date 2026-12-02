# syntax=docker/dockerfile:1.7
# aman-minio-ce-build — reproducible MinIO Community Edition source build.
#
# Target release : RELEASE.2025-09-07T16-13-09Z
# Source commit  : 07c3a429bfed433e49018cb0f78a52145d4bedeb
# Go toolchain   : 1.24.6 (linux/amd64, CGO disabled)
#
# Provenance: adapted from the AMAN development build definition
# (docker/minio/Dockerfile.source) with owner authorisation. This file
# contains no AMAN application source, credentials, or configuration — only
# the pinned upstream MinIO build procedure and verified image digests.
#
# The build context MUST be a wrapper directory containing a pristine Git
# checkout of https://github.com/minio/minio at the commit above in a
# `source/` subdirectory. Do not use the upstream checkout directly as the
# context: its own `.dockerignore` excludes `.git`, which this build verifies
# and uses for the upstream version/linker injection.
#
# NOTE: This image is NOT byte-identical to the historical upstream image.
# The original UBI base digest is unknown; the runtime below pins the closest
# available UBI 9 Micro 9.6 digest at preparation time.

ARG GO_BUILDER_IMAGE=golang:1.24.6-alpine@sha256:c8c5f95d64aa79b6547f3b626eb84b16a7ce18a139e3e9ca19a8c078b85ba80d
ARG RUNTIME_IMAGE=registry.access.redhat.com/ubi9/ubi-micro:9.6@sha256:990002083442f6a93cd3249da32ecb7c3f6be778a1bec3a73a9c17fbc40edc15

FROM ${GO_BUILDER_IMAGE} AS source-builder

ARG MINIO_SOURCE_COMMIT=07c3a429bfed433e49018cb0f78a52145d4bedeb
ARG MINIO_RELEASE_TAG=RELEASE.2025-09-07T16-13-09Z
ARG STATIC_CURL_URL=https://github.com/moparisthebest/static-curl/releases/download/v8.11.0/curl-amd64
ARG STATIC_CURL_SHA256=d18aa1f4e03b50b649491ca2c401cd8c5e89e72be91ff758952ad2ab5a83135d
ARG GO_BUILD_PARALLELISM=4

# Upstream Makefile build settings, plus read-only module resolution.
# MINIO_RELEASE=RELEASE is required by buildscripts/gen-ldflags.go to emit a
# RELEASE.* version string (the plain `make build` default emits DEVELOPMENT.*).
# GOMAXPROCS caps compiler parallelism; it does not alter the produced binary.
ENV CGO_ENABLED=0 \
    GOOS=linux \
    GOARCH=amd64 \
    GOFLAGS=-mod=readonly \
    MINIO_RELEASE=RELEASE \
    GOMAXPROCS=${GO_BUILD_PARALLELISM}

RUN apk add --no-cache ca-certificates curl git bash make perl

WORKDIR /src

COPY source/ ./

# Verify the exact pinned source, then run the upstream build path:
# `make build` -> gen-ldflags.go -> go build -tags kqueue -trimpath.
RUN set -eux; \
    test "$(git rev-parse HEAD)" = "${MINIO_SOURCE_COMMIT}"; \
    git diff --quiet; \
    git diff --cached --quiet; \
    git tag --points-at HEAD | grep -qx "${MINIO_RELEASE_TAG}"; \
    go version; \
    go env GOVERSION GOOS GOARCH CGO_ENABLED GOFLAGS GOROOT GOPATH GOMAXPROCS; \
    go mod download; \
    go mod verify; \
    make build; \
    test -x ./minio; \
    version_output="$(./minio --version 2>&1)"; \
    echo "${version_output}"; \
    echo "${version_output}" | grep -q "${MINIO_RELEASE_TAG}"; \
    echo "${version_output}" | grep -q "${MINIO_SOURCE_COMMIT}"

# Runtime support files: static curl (health checks), CA certificates, the
# upstream entrypoint, and the upstream licence/credits files.
RUN set -eux; \
    mkdir -p /out; \
    cp ./minio /out/minio; \
    cp dockerscripts/docker-entrypoint.sh /out/docker-entrypoint.sh; \
    cp LICENSE /out/LICENSE; \
    cp CREDITS /out/CREDITS; \
    cp /etc/ssl/certs/ca-certificates.crt /out/ca-certificates.crt; \
    curl -fsSL "${STATIC_CURL_URL}" -o /out/curl; \
    echo "${STATIC_CURL_SHA256}  /out/curl" | sha256sum -c -; \
    chmod 0755 /out/curl; \
    /out/curl --version

FROM ${RUNTIME_IMAGE}

ARG MINIO_SOURCE_COMMIT=07c3a429bfed433e49018cb0f78a52145d4bedeb
ARG MINIO_RELEASE_TAG=RELEASE.2025-09-07T16-13-09Z
ARG STATIC_CURL_VERSION=8.11.0

LABEL name="MinIO" \
      vendor="MinIO Inc <dev@min.io>" \
      maintainer="AMAN Research & Consulting" \
      version="${MINIO_RELEASE_TAG}" \
      release="${MINIO_RELEASE_TAG}" \
      summary="MinIO is a High Performance Object Storage, API compatible with Amazon S3 cloud storage service." \
      description="MinIO object storage is fundamentally different. Designed for performance and the S3 API, MinIO is ideal for large, private cloud environments with stringent security requirements and delivers mission-critical availability across a diverse range of workloads." \
      org.opencontainers.image.title="MinIO (AMAN source build)" \
      org.opencontainers.image.source="https://github.com/minio/minio" \
      org.opencontainers.image.revision="${MINIO_SOURCE_COMMIT}" \
      org.opencontainers.image.version="${MINIO_RELEASE_TAG}" \
      org.opencontainers.image.licenses="AGPL-3.0" \
      io.aman-research.minio-source-commit="${MINIO_SOURCE_COMMIT}" \
      io.aman-research.static-curl-version="${STATIC_CURL_VERSION}"

# Preserve the upstream runtime environment contract.
ENV MINIO_ACCESS_KEY_FILE=access_key \
    MINIO_SECRET_KEY_FILE=secret_key \
    MINIO_ROOT_USER_FILE=access_key \
    MINIO_ROOT_PASSWORD_FILE=secret_key \
    MINIO_KMS_SECRET_KEY_FILE=kms_master_key \
    MINIO_UPDATE_MINISIGN_PUBKEY=RWTx5Zr1tiHQLwG9keckT0c45M3AGeHD6IvimQHpyRywVWGbP1aVSGav \
    MINIO_CONFIG_ENV_FILE=config.env \
    MC_CONFIG_DIR=/tmp/.mc

COPY --from=source-builder /out/minio /usr/bin/minio
COPY --from=source-builder /out/curl /usr/bin/curl
COPY --from=source-builder /out/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=source-builder /out/docker-entrypoint.sh /usr/bin/docker-entrypoint.sh
COPY --from=source-builder /out/LICENSE /licenses/LICENSE
COPY --from=source-builder /out/CREDITS /licenses/CREDITS

# The historical image used `chmod -R 777 /usr/bin`; this build deliberately
# uses normal executable permissions instead.
RUN chmod 0755 /usr/bin/minio /usr/bin/curl /usr/bin/docker-entrypoint.sh

EXPOSE 9000 9001
VOLUME ["/data"]

ENTRYPOINT ["/usr/bin/docker-entrypoint.sh"]
CMD ["minio"]
