# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.0.0] - 2026-12-10

### Upgrading to v2.0.0

1. **Pin and verify release archives in CI**: Run `aav` in a `checkout: none` job from a pinned `>=2.0.0` release archive verified with both `sha256sum -c` and `gh attestation verify --bundle` (avoid `go run` on untrusted checkouts or unpinned floating installs). Each GitHub Release page now includes ready-to-paste `AAV_VERSION` and `AAV_SHA256` values.
2. **Replace `--token` with `AAV_TOKEN` or `--token-stdin`**: The `--token` CLI flag has been removed to keep secrets out of process arguments.
3. **Use canonical HTTPS `AAV_ORG_URL`**: `AAV_ORG_URL` / `--org-url` must use `https://` on default port 443 and match `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` when set in Azure Pipelines (or `dev.azure.com/<org>` / `<org>.visualstudio.com` outside Pipelines).
4. **Update Go module imports to `/v2`**: Library or `go install` callers must use `github.com/launchbynttdata/launch-ado-automatic-versioner/v2`.

### Added

- `--token-stdin` flag to read the Azure DevOps token from standard input (up to 64 KiB, trimmed) alongside `AAV_TOKEN`, with `AAV_TOKEN` taking precedence and redacted conflict logging.
- `pr-label --use-pr-title` to derive bump intent from conventional commit PR titles (parsed via `github.com/leodido/go-conventionalcommits`).
- `pr-label --allow-branch-name-fallback` to fall back to branch-prefix bump mapping when the PR title is not a valid conventional commit.
- Azure Pipelines `##vso[task.logissue type=warning;]` output when branch-name fallback is used.
- Structured exit codes for `pr-label`: `3` for semantic validation failures (invalid PR title without fallback); `2` for ADO API failures. Other subcommands still typically exit `1`.
- Documented PR-title scope (title only, not description), `!` as the practical breaking-change marker, and rejection of unknown commit types.

### Changed

- **BREAKING:** Updated Go module path to `github.com/launchbynttdata/launch-ado-automatic-versioner/v2` for Go v2 semantic import versioning (install via `go install github.com/launchbynttdata/launch-ado-automatic-versioner/v2@v2.0.0`).
- Updated minimum Go toolchain version and Docker builder base image (`golang:1.27.4`, pinned by SHA-256 digest) to Go `1.27.4`.
- Updated Docker runtime base image from `ubuntu:24.04` to `ubuntu:26.04` LTS (pinned by SHA-256 digest).

### Fixed

- Fixed `Dockerfile` runtime command by copying the built binary to `/app/aav` and using `ENTRYPOINT ["/app/aav"]` instead of unexpanded `CMD ["./${BINARY_NAME}"]` (#48).

### Removed

- **BREAKING:** Removed the `--token` CLI flag so tokens are never exposed in process arguments (`ps` / `/proc`). Pass credentials via the `AAV_TOKEN` environment variable or pipe them over standard input with `--token-stdin`.

### Security

- **BREAKING:** Validated and canonicalized `AAV_ORG_URL` / `--org-url` (requiring HTTPS on default port 443 with no userinfo, query, fragment, IP literals, or relative segments) and enforced trusted-host binding: when `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` is set, the organization URL must match the same Azure DevOps Services organization (`dev.azure.com/<org>` and `<org>.visualstudio.com` treated as equivalent) or the exact custom HTTPS host (replacing default cloud hosts); when unset, only official Microsoft Azure DevOps Services cloud endpoints (`dev.azure.com/<org>` and `<org>.visualstudio.com`) are accepted (documented as defense-in-depth for `AAV_ORG_URL` / `--org-url` inputs rather than process-environment control).
- Replaced userinfo-embedded PAT clone URLs in the integration test harness (`integration/cli_test.go`) with credential-free repository URLs and child-process-scoped `GIT_CONFIG_*` `http.extraHeader` authentication so secrets are never written to `.git/config` or child-process `argv`.
- Added signed SLSA v1.0 build provenance attestations (`actions/attest`, uploaded as `attestation.jsonl`) to the release workflow so release archives and `checksums.txt` can be verified against the bundle with `gh attestation verify` without a GitHub token or GitHub API call (or offline with `--custom-trusted-root`).

## [1.1.0] - 2025-12-16

### Added

- Floating tag management for `create-tag --tag-mode release`, including the `--use-floating-tags` / `AAV_USE_FLOATING_TAGS` switch, automatic detection of existing floating refs, and annotated tag recreation so `v<major>` pointers always track the latest release.

## [1.0.2] - 2025-12-10

### Added

- Embedded semantic version/build date metadata via ldflags, exposed through a new `aav version` command.
- Introduced a reusable `internal/cli` package plus a root-level `main.go` so the tool can be installed directly via `go install github.com/launchbynttdata/launch-ado-automatic-versioner@<version>`.

### Security

- Implemented redaction for sensitive configuration values (e.g., tokens) in logs when conflicts occur between environment variables and CLI flags.
