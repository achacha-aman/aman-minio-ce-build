# aman-minio-ce-build

Isolated, **build-only** public repository for reproducible source builds of
MinIO Community Edition. It exists to compile one pinned upstream MinIO release
on GitHub-hosted runners and publish the outputs as downloadable workflow
artifacts. It is **not** an application repository and deploys nothing.

Created under explicit owner authorisation (Option A: a separate public,
build-only GitHub repository). That authorisation does not extend to
modifying, publishing, or deploying the AMAN Research application.

## What this repository does

The single GitHub Actions workflow (`.github/workflows/build-minio.yml`):

1. Clones the pinned upstream MinIO source at an exact commit.
2. Verifies the source commit, release tag, clean worktree, and the SHA-256
   integrity of the upstream `go.mod` and `go.sum`.
3. Builds the Linux AMD64 binary inside a digest-pinned Go builder image using
   the upstream `make build` procedure (`go build -tags kqueue -trimpath` with
   linker flags from `buildscripts/gen-ldflags.go`).
4. Assembles a runtime image on a digest-pinned UBI 9 Micro base with the
   upstream entrypoint, CA certificates, licence files, and a checksum-pinned
   static curl.
5. Verifies the image architecture, entrypoint, exposed ports, the binary's
   reported release/commit, and basic MinIO behaviour (health endpoint) in a
   disposable container on the runner.
6. Publishes the binary, image tarball, SHA-256 checksums, build metadata, and
   full build log as GitHub Actions artifacts.

Compilation happens exclusively on GitHub-hosted runners, never on the owner's
laptop. Artifacts are downloadable; nothing is automatically deployed.

## Pinned build specification

| Input | Value |
|---|---|
| Source repository | `https://github.com/minio/minio.git` |
| Source commit | `07c3a429bfed433e49018cb0f78a52145d4bedeb` |
| Release tag | `RELEASE.2025-09-07T16-13-09Z` |
| Go toolchain | `1.24.6` |
| Platform | `linux/amd64`, `CGO_ENABLED=0` |
| Module resolution | `GOFLAGS=-mod=readonly` (upstream `go.mod`/`go.sum` preserved) |
| Release label | `MINIO_RELEASE=RELEASE` (avoids a `DEVELOPMENT.*` build label) |
| `go.mod` SHA-256 | `e362dbf17ddb50992fe199e0d777b3da147ec398e6db9e590fef2a573060acb1` |
| `go.sum` SHA-256 | `e81f196b31076aa8928bcf74456d1a9c20113aca174089bc5c7d0642de3b316f` |
| Go builder image | `golang:1.24.6-alpine@sha256:c8c5f95d64aa79b6547f3b626eb84b16a7ce18a139e3e9ca19a8c078b85ba80d` |
| Runtime image | `registry.access.redhat.com/ubi9/ubi-micro:9.6@sha256:990002083442f6a93cd3249da32ecb7c3f6be778a1bec3a73a9c17fbc40edc15` |
| Static curl | `https://github.com/moparisthebest/static-curl/releases/download/v8.11.0/curl-amd64` |
| Static curl SHA-256 | `d18aa1f4e03b50b649491ca2c401cd8c5e89e72be91ff758952ad2ab5a83135d` |

No floating tags (`latest`, `ubuntu-latest`) are used for any build input. The
`Dockerfile` in this repository is adapted from the verified AMAN development
build definition (`docker/minio/Dockerfile.source`) with owner authorisation;
it contains only the upstream MinIO build procedure and no AMAN application
material.

## Repository isolation

This repository contains **no** AMAN application source code, credentials,
customer data, database dumps, MinIO volumes, environment files, or private
configuration. It is not a remote of the AMAN application repository, and
nothing from the AMAN repository is committed, pushed, or deployed here. Build
outputs are published only as downloadable GitHub Actions artifacts.

## Verifying a downloaded artifact

After downloading the workflow artifact and extracting it:

```bash
sha256sum -c checksums.txt          # verifies minio binary + image tarball
./minio --version                    # must report RELEASE.2025-09-07T16-13-09Z
                                      # and commit 07c3a429bfed433e49018cb0f78a52145d4bedeb
cat build-metadata.json              # full pinned-input and result metadata
```

On Linux with Docker available, the image can be loaded with
`docker load < aman-minio-ce-image.tar.gz`.

## Reproducibility scope

A successful build is **not** by itself a reproducibility claim.

Pinned inputs (identical across runs):

- upstream source commit and release tag (verified before and during the
  build, including clean-worktree and tag checks inside the builder);
- `go.mod`/`go.sum` SHA-256 (upstream module integrity preserved, enforced
  with `-mod=readonly` and `go mod verify`);
- Go builder image by digest (toolchain 1.24.6, `GOPATH`/`GOROOT` fixed by the
  image, which matters because upstream `gen-ldflags.go` injects them);
- UBI runtime base image by digest;
- static curl by URL + SHA-256;
- build flags and environment (`CGO_ENABLED=0`, `GOOS=linux`, `GOARCH=amd64`,
  `-tags kqueue -trimpath`, `MINIO_RELEASE=RELEASE`).

Remaining non-reproducible elements (documented, not eliminated):

- the GitHub-hosted runner image (`ubuntu-24.04`) and its Docker/BuildKit
  versions roll over time; they do not affect the compiled binary because all
  compilation happens inside the pinned builder image, but the image tarball's
  layers and timestamps will differ between runs;
- module downloads come over the network; their integrity is guaranteed by
  the release's committed `go.sum` (verified by `go mod verify`), not by a
  local mirror;
- the historical upstream UBI base digest is unknown, so the runtime image is
  **not** byte-identical to the historical upstream image; the closest
  available UBI 9 Micro 9.6 digest is pinned instead;
- `GOMAXPROCS` (build parallelism) does not alter the produced binary;
- binary-level reproduction relative to the reference operational binary
  (SHA-256 `7c5bd8512c6e966455b1d198209358b2d191c77a83ab377c4073281065fb855f`)
  is checked and recorded in `build-metadata.json` as
  `binary_matches_reference`; the honest result is reported either way.

## Boundaries

This repository stops after build and validation. Local installation, runtime
replacement, storage cutover, and AMAN application integration are separate
decisions and are not performed by anything in this repository.
