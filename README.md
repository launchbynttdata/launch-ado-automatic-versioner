# AAV – ADO Automatic Versioner

[![Latest Release](https://img.shields.io/github/v/release/launchbynttdata/launch-ado-automatic-versioner?label=latest%20release)](https://github.com/launchbynttdata/launch-ado-automatic-versioner/releases/latest)

`aav` is a Go-based CLI that keeps Azure DevOps (ADO) repositories on semantic-versioning rails. It reads bump intent from branch names and pull-request labels, propagates that intent through merge validation, and creates annotated SemVer release or RC tags directly in ADO Git.

## Key Features

- Automatic branch → bump mapping with conflict-safe PR labeling
- Optional PR-title mode: derive bump intent from conventional commit PR titles (with optional branch-name fallback)
- PR merge inference that survives squash merges and defaults safely when strict mode is off
- Release and RC tag planning using validated SemVer math (powered by `github.com/blang/semver/v4`)
- Annotated tag creation through the official Azure DevOps SDK with tagger metadata and commit targeting
- Env > flag > default configuration precedence with structured logging (Zap)
- Pure business-logic layer with exhaustive unit tests and Azure-friendly integration tests

## Quick Start

```bash
# Build the CLI
GOOS=$(go env GOOS) GOARCH=$(go env GOARCH) go build -o ./bin/aav ./cmd/aav

# Verify embedded build metadata
./bin/aav version

# Add semver labels to a PR during validation
AAV_ORG_URL=... AAV_PROJECT=... AAV_REPO=... AAV_TOKEN=... \
AAV_PR_ID=1234 AAV_SOURCE_BRANCH=feature/awesome-fix \
./bin/aav pr-label

# Infer the bump after a squash merge (strict mode errors when no PR is found)
AAV_COMMIT_SHA=$(git rev-parse HEAD) AAV_STRICT=true ./bin/aav infer-bump

# Create a release tag for the merge commit (bump provided via infer-bump output)
AAV_BUMP=minor AAV_TAG_MODE=release AAV_COMMIT_SHA=$(git rev-parse HEAD) \
AAV_TAGGER_NAME="Build Bot" AAV_TAGGER_EMAIL=ci@example.com ./bin/aav create-tag
```

### Running in Azure Pipelines

- **Trust boundary & least privilege**: Never execute `aav` from an untrusted pull-request checkout (`go run ./cmd/aav`) inside a job that holds credentials able to mutate pull-request or repository state. Instead, download a pinned release archive and verify **both** its SHA-256 digest (`sha256sum -c`) and its signed SLSA build provenance attestation (`gh attestation verify`) before executing the binary, inside a `checkout: none` job. Because `aav pr-label` needs only the Azure DevOps REST API and pipeline metadata, the job can use `checkout: none`, so untrusted pull-request code is never present in the credentialed workspace. If your pipeline also compiles or tests the pull request, run those steps in a separate job without `AAV_TOKEN` or `System.AccessToken`.
- **Pipeline definition boundary**: In Azure Repos PR validation, the pipeline YAML can be evaluated from the pull request's merge ref. If contributors can edit that YAML in PRs, they can also alter these controls. Teams that need a hard boundary should enforce required templates (`extends`) and/or protected resources so untrusted PR authors cannot relax credentialed-job safeguards.
- **Safe parameter passing**: Map Azure Pipelines expressions (such as `$(System.PullRequest.SourceBranch)`) into `AAV_*` environment variables via the step's `env:` block rather than interpolating them directly into shell scripts.
- **PR validation**: call `aav pr-label` in a dedicated `checkout: none` job before policy evaluation. Give the job identity only the repository permissions needed to read and label pull requests (`Contribute to pull requests`).
- **Release permission scope**: the release tagging job (`TagRelease`) also needs repository permission to create Git tags (for example, `Create tag`) in addition to PR-labeling permissions.
- **Pinned archive & provenance scope**: replace `<version>` with a `v2.0.0+` release (without the leading `v`, for example `2.0.0`) and `<sha256-from-checksums.txt>` with the matching `Linux_x86_64.tar.gz` digest from that release's `checksums.txt`. Each `v2.0.0+` [Latest Release](https://github.com/launchbynttdata/launch-ado-automatic-versioner/releases/latest) page prints ready-to-paste `AAV_VERSION` and `AAV_SHA256` values alongside `checksums.txt` and `attestation.jsonl`. The install step verifies both the pinned SHA-256 digest and the release's `attestation.jsonl` Sigstore bundle (which needs no GitHub token or GitHub API call, though full air-gapped verification also requires `--custom-trusted-root`). `gh` CLI must be installed on the agent (preinstalled on Microsoft-hosted Ubuntu agents). Use the matching archive name and digest on ARM or Windows agents.
- **Main pipeline**: run `aav infer-bump` to capture bump intent, export its stdout, then invoke `aav create-tag` (release or RC mode) with that bump.

#### Finding and verifying the latest attested release

When setting or updating `AAV_VERSION` and `AAV_SHA256` in a pipeline or shared template, run this lookup **locally as a maintainer** (never dynamically at runtime inside CI). You can either copy the pinned values directly from the [Latest Release page](https://github.com/launchbynttdata/launch-ado-automatic-versioner/releases/latest) or run this local `gh` command, which verifies `attestation.jsonl` over `checksums.txt` before printing the pin:

```bash
(
  set -euo pipefail
  TMP_LOOKUP=$(mktemp -d)
  trap 'rm -rf "$TMP_LOOKUP"' EXIT
  TAG=$(gh release view --repo launchbynttdata/launch-ado-automatic-versioner --json tagName --jq .tagName)
  VERSION="${TAG#v}"
  if ! printf '%s\n' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || [ "${VERSION%%.*}" -lt 2 ]; then
    echo "Latest release (${TAG}) predates v2.0.0 SLSA attestations; pass an explicit >=2.0.0 tag." >&2
    exit 1
  fi
  gh release download "$TAG" --repo launchbynttdata/launch-ado-automatic-versioner \
    --dir "$TMP_LOOKUP" --pattern checksums.txt --pattern attestation.jsonl
  gh attestation verify "$TMP_LOOKUP/checksums.txt" \
    --repo launchbynttdata/launch-ado-automatic-versioner \
    --signer-workflow launchbynttdata/launch-ado-automatic-versioner/.github/workflows/release.yml \
    --source-ref "refs/tags/${TAG}" \
    --deny-self-hosted-runners \
    --bundle "$TMP_LOOKUP/attestation.jsonl"
  SHA256=$(awk -v f="launch-ado-automatic-versioner_${VERSION}_Linux_x86_64.tar.gz" '$2 == f {print $1; count++} END {if (count != 1) exit 1}' "$TMP_LOOKUP/checksums.txt")
  printf "AAV_VERSION: '%s'\nAAV_SHA256: '%s'\n" "$VERSION" "$SHA256"
)
```

#### 1. Shared variables and verified install steps

```yaml
variables:
  AAV_VERSION: '<version>'
  AAV_SHA256: '<sha256-from-checksums.txt>'
  AAV_ORG_URL: $(System.TeamFoundationCollectionUri)
  AAV_PROJECT: $(System.TeamProject)
  AAV_REPO: $(Build.Repository.Name)
  AAV_LABEL_PREFIX: semver-

steps:
  - checkout: none
  - script: |
      set -euo pipefail
      if ! printf '%s\n' "${AAV_VERSION}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || [ "${AAV_VERSION%%.*}" -lt 2 ]; then
        echo "Set AAV_VERSION to an exact >=2.0.0 release (for example, 2.0.0)" >&2
        exit 1
      fi
      if ! printf '%s\n' "${AAV_SHA256}" | grep -Eq '^[0-9A-Fa-f]{64}$'; then
        echo "Set AAV_SHA256 to the 64-character SHA-256 digest from checksums.txt" >&2
        exit 1
      fi
      TMP_DIR=$(mktemp -d "${AGENT_TEMP_DIR}/aav-install.XXXXXX")
      trap 'rm -rf "${TMP_DIR}"' EXIT
      RELEASE_URL="https://github.com/launchbynttdata/launch-ado-automatic-versioner/releases/download/v${AAV_VERSION}"
      ARCHIVE="launch-ado-automatic-versioner_${AAV_VERSION}_Linux_x86_64.tar.gz"
      curl -fsSLo "${TMP_DIR}/${ARCHIVE}" "${RELEASE_URL}/${ARCHIVE}"
      curl -fsSLo "${TMP_DIR}/attestation.jsonl" "${RELEASE_URL}/attestation.jsonl"
      printf '%s  %s\n' "${AAV_SHA256}" "${TMP_DIR}/${ARCHIVE}" | sha256sum -c -
      gh attestation verify "${TMP_DIR}/${ARCHIVE}" \
        --repo launchbynttdata/launch-ado-automatic-versioner \
        --signer-workflow launchbynttdata/launch-ado-automatic-versioner/.github/workflows/release.yml \
        --source-ref "refs/tags/v${AAV_VERSION}" \
        --deny-self-hosted-runners \
        --bundle "${TMP_DIR}/attestation.jsonl"
      tar -xzf "${TMP_DIR}/${ARCHIVE}" -C "${TMP_DIR}" launch-ado-automatic-versioner
      install -m 0755 "${TMP_DIR}/launch-ado-automatic-versioner" "${AGENT_TEMP_DIR}/aav"
    displayName: Install verified aav binary
    env:
      AAV_VERSION: $(AAV_VERSION)
      AAV_SHA256: $(AAV_SHA256)
      AGENT_TEMP_DIR: $(Agent.TempDirectory)
```

#### 2. PR validation and post-merge release tagging jobs

```yaml
jobs:
  # PR validation job (pr-label)
  - job: LabelPR
    condition: eq(variables['Build.Reason'], 'PullRequest')
    steps:
      # First include "- checkout: none" and "Install verified aav binary" from snippet 1 above, then continue the job's steps list with:
      - script: |
          set -euo pipefail
          "${AGENT_TEMP_DIR}/aav" pr-label
        displayName: Apply semver label
        env:
          AGENT_TEMP_DIR: $(Agent.TempDirectory)
          AAV_TOKEN: $(System.AccessToken)
          AAV_PR_ID: $(System.PullRequest.PullRequestId)
          AAV_SOURCE_BRANCH: $(System.PullRequest.SourceBranch)

      # Optional: derive bump from conventional commit PR titles
      # - script: |
      #     set -euo pipefail
      #     "${AGENT_TEMP_DIR}/aav" pr-label
      #   displayName: Apply semver label from PR title
      #   env:
      #     AGENT_TEMP_DIR: $(Agent.TempDirectory)
      #     AAV_TOKEN: $(System.AccessToken)
      #     AAV_PR_ID: $(System.PullRequest.PullRequestId)
      #     AAV_USE_PR_TITLE: 'true'
      #
      # Optional: PR title preferred, branch prefix fallback on invalid titles
      # - script: |
      #     set -euo pipefail
      #     "${AGENT_TEMP_DIR}/aav" pr-label
      #   displayName: Apply semver label (title with branch fallback)
      #   env:
      #     AGENT_TEMP_DIR: $(Agent.TempDirectory)
      #     AAV_TOKEN: $(System.AccessToken)
      #     AAV_PR_ID: $(System.PullRequest.PullRequestId)
      #     AAV_SOURCE_BRANCH: $(System.PullRequest.SourceBranch)
      #     AAV_USE_PR_TITLE: 'true'
      #     AAV_ALLOW_BRANCH_NAME_FALLBACK: 'true'

  # Post-merge release tagging job (infer-bump + create-tag)
  - job: TagRelease
    condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/main'), ne(variables['Build.Reason'], 'PullRequest'))
    steps:
      # First include "- checkout: none" and "Install verified aav binary" from snippet 1 above, then continue the job's steps list with:
      - script: |
          set -euo pipefail
          BUMP=$("${AGENT_TEMP_DIR}/aav" infer-bump)
          echo "##vso[task.setvariable variable=AAV_BUMP]$BUMP"
        displayName: Infer bump
        env:
          AGENT_TEMP_DIR: $(Agent.TempDirectory)
          AAV_TOKEN: $(System.AccessToken)
          AAV_COMMIT_SHA: $(Build.SourceVersion)
      - script: |
          set -euo pipefail
          "${AGENT_TEMP_DIR}/aav" create-tag
        displayName: Create release tag
        env:
          AGENT_TEMP_DIR: $(Agent.TempDirectory)
          AAV_TOKEN: $(System.AccessToken)
          AAV_COMMIT_SHA: $(Build.SourceVersion)
          AAV_TAG_MODE: release
          AAV_BUMP: $(AAV_BUMP)
```

## Configuration Reference

| Purpose | Environment Variable | Flag | Default | Notes |
| --- | --- | --- | --- | --- |
| Org URL | `AAV_ORG_URL` | `--org-url` | _required_ | Absolute `https://` URL on default port 443 with no userinfo, query, or fragment; must match `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` when running in Azure Pipelines, or `dev.azure.com` / `<org>.visualstudio.com` outside Pipelines |
| Project | `AAV_PROJECT` | `--project` | _required_ | ADO project name |
| Repository | `AAV_REPO` | `--repo` | _required_ | Git repo name |
| Token | `AAV_TOKEN` | `--token-stdin` | _required_ | PAT or `System.AccessToken` (via env or stdin; never pass secrets in CLI args) |
| Log level | `AAV_LOG_LEVEL` | `--log-level` | `terse` | `verbose` prints config + trace |
| Label prefix | `AAV_LABEL_PREFIX` | `--label-prefix` | `semver-` | Empty string allowed |
| Major label | `AAV_LABEL_MAJOR` | `--label-major` | derived | Overrides prefix value |
| Minor label | `AAV_LABEL_MINOR` | `--label-minor` | derived | Overrides prefix value |
| Patch label | `AAV_LABEL_PATCH` | `--label-patch` | derived | Overrides prefix value |
| Major branch prefixes | `AAV_BRANCH_MAJOR_PREFIXES` | `--branch-major-prefix` | `breaking/,major/` | Repeatable flag; env uses comma-separated list (e.g. `breaking/,major/`) |
| Minor branch prefixes | `AAV_BRANCH_MINOR_PREFIXES` | `--branch-minor-prefix` | `feature/,minor/` | Repeatable flag; env uses comma-separated list (e.g. `feature/,minor/`) |
| Patch branch prefixes | `AAV_BRANCH_PATCH_PREFIXES` | `--branch-patch-prefix` | `bugfix/,fix/,hotfix/,chore/,patch/` | Repeatable flag; env uses comma-separated list (e.g. `bugfix/,fix/`) |
| PR ID | `AAV_PR_ID` | `--pr-id` | _required by pr-label_ | Integer > 0 |
| Source branch | `AAV_SOURCE_BRANCH` | `--source-branch` | _required by pr-label (branch mode)_ | Branch that triggered PR; required when `--allow-branch-name-fallback` is set |
| Use PR title | `AAV_USE_PR_TITLE` | `--use-pr-title` | `false` | Parse PR title as a conventional commit for bump intent |
| Branch fallback | `AAV_ALLOW_BRANCH_NAME_FALLBACK` | `--allow-branch-name-fallback` | `false` | With `--use-pr-title`, fall back to branch prefixes when the title is invalid |
| Commit SHA | `AAV_COMMIT_SHA` | `--commit-sha` | _required by infer-bump/create-tag_ | 40-char SHA |
| Strict mode | `AAV_STRICT` | `--strict` | `false` | Only applies to `infer-bump` |
| Tag mode | `AAV_TAG_MODE` | `--tag-mode` | _required by create-tag_ | `release` or `rc` |
| Bump intent | `AAV_BUMP` | `--bump` | _required by create-tag_ | `major`, `minor`, `patch` |
| Base version | `AAV_BASE_VERSION` | `--base-version` | none | Used when no stable tags exist |
| Tag message | `AAV_TAG_MESSAGE` | `--tag-message` | empty | Stored in annotated tag |
| Tagger name | `AAV_TAGGER_NAME` | `--tagger-name` | `aav` | Recorded in annotated tag |
| Tagger email | `AAV_TAGGER_EMAIL` | `--tagger-email` | `aav@example.com` | Recorded in annotated tag |
| Tag prefix | `AAV_TAG_PREFIX` | `--tag-prefix` | empty | Prepended to computed tag names (set to `v` for legacy repos) |
| Floating tags | `AAV_USE_FLOATING_TAGS` | `--use-floating-tags` | `false` | Maintain short `v<major>` refs that track the latest release major; detected automatically when such refs already exist |

> **Precedence**: environment variables always win over explicit flags; conflicts are logged in both terse and verbose modes.

> **Breaking change (`--token` removed)**: The `--token <value>` CLI flag was removed so secrets are not exposed in process arguments. Supply the Azure DevOps token through the `AAV_TOKEN` environment variable (recommended in CI) or via standard input using `--token-stdin` (for example, `printf '%s' "$TOKEN" | aav pr-label --token-stdin ...`).

> **Trusted organization hosts & known limitation**: `aav` does not expose a CLI flag or `AAV_*` environment variable to expand trusted hosts. When `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` is present (automatically set by Azure Pipelines on both Azure DevOps Services and Azure DevOps Server), `AAV_ORG_URL` / `--org-url` must target the same Azure DevOps Services organization (`https://dev.azure.com/<org>` and `https://<org>.visualstudio.com` are treated as equivalent for the same `<org>`) or the exact same custom HTTPS hostname as `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI`, replacing the default Microsoft cloud allowlist. When `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` is unset, `aav` falls back to allowing official Microsoft Azure DevOps Services cloud endpoints (`dev.azure.com/<org>` and `<org>.visualstudio.com`).
>
> **Known limitation**: Checking `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` is a defense-in-depth guardrail against callers who can only influence `AAV_ORG_URL` or `--org-url` (for example, pipeline parameters or variables passed into a protected template), **not** against an actor who controls the process environment or shell step. Anyone able to modify the process environment can unset `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` (re-enabling any tenant on `dev.azure.com` / `<org>.visualstudio.com`, including an attacker-owned Azure DevOps organization) or set `SYSTEM_TEAMFOUNDATIONCOLLECTIONURI` to match an arbitrary HTTPS host. Always protect pipeline YAML via `extends` templates / branch policies and keep `AAV_ORG_URL` pinned in protected pipeline configuration when a token is present.

> **Branch prefix env format**: When using the environment variables above, provide comma-separated prefixes with no quotes (e.g. `AAV_BRANCH_MINOR_PREFIXES=feature/,minor/`). Use the repeatable CLI flags when you prefer to specify each prefix individually.

### PR title conventional commits

When `--use-pr-title` is enabled, `pr-label` fetches the PR title from ADO and parses it as a [Conventional Commit](https://www.conventionalcommits.org/) header. Scoped titles are supported (e.g. `chore(ci): update pipelines`, `feat(enhancement): add capability`).

Only the **PR title** is inspected — not the PR description/body. In practice, mark breaking changes with `!` in the title (`feat!: …` or `fix(api)!: …`). A multiline title that embeds a `BREAKING CHANGE:` footer is also recognized, but Azure DevOps titles are typically single-line, so the `!` marker is the reliable ADO pattern.

| Condition | Bump |
| --- | --- |
| Breaking change (`!` in the title header, or `BREAKING CHANGE` footer in the title text) | `major` |
| `feat` | `minor` |
| `perf` | `minor` |
| `fix` | `patch` |
| Other conventional types (`chore`, `docs`, `refactor`, `ci`, `test`, `build`, `style`, `revert`) | `patch` |

Types outside that allowlist (for example `infra:` or `deps:`) are **rejected** with exit code `3` when fallback is disabled — they do not default to patch.

When `--allow-branch-name-fallback` is set and the title is invalid, bump intent falls back to branch prefixes. The CLI emits a loud Zap warning (including the invalid title) and writes this exact Azure Pipelines warning line to stdout:

```text
##vso[task.logissue type=warning;]Semver calculation fallback to branch name
```

### Exit codes

Structured exit codes currently apply to **`pr-label`**. Other subcommands still exit `1` for most failures.

| Code | Meaning |
| --- | --- |
| `0` | Success |
| `1` | Configuration or CLI validation error |
| `2` | Azure DevOps API error |
| `3` | Semantic validation error (invalid conventional commit PR title when fallback is disabled) |

## Subcommands

| Command | When to use | Behavior |
| --- | --- | --- |
| `pr-label` | Pull-request validation | Resolves bump intent from the source branch (default) or PR title (`--use-pr-title`), ensures the expected semver label exists, loudly warns on conflicts, and never removes user labels. Invalid PR titles fail with exit code 3 unless `--allow-branch-name-fallback` is enabled. |
| `infer-bump` | Main-branch CI after squash merge | Locates the PR by merge commit, rehydrates bump intent from labels, defaults to `patch` unless `--strict` is set. Prints `major`, `minor`, or `patch` to stdout for scripting. |
| `create-tag` | Release/RC tagging stages | Discovers existing tags, computes the next SemVer (release or RC), and creates an annotated tag on the desired commit with full trace logging. |
| `version` | Introspection | Prints the embedded semantic version and build date for the running binary. |

### Floating Tags

`aav create-tag --tag-mode release` can also maintain **floating** `v<major>` refs that always point at the most recent patch of the newest release line:

- Opt in via `--use-floating-tags` / `AAV_USE_FLOATING_TAGS`, or let the tool detect an existing floating tag that already tracks a valid SemVer release.
- Floating refs are only created or updated in **release** mode, and only for the highest major version (e.g., when `2.x` is current, only `v2` moves; creating `3.0.0` also creates `v3`).
- Updates are performed by deleting the previous ref (when present) and recreating it as an annotated tag using the **exact same metadata** (tagger, message, commit) as the freshly minted SemVer tag. This movement is automatic for virtual floating refs; SemVer release and RC tags are never moved.
- Detection requires that the floating ref’s commit matches a non-RC SemVer tag so repositories that already use floating tags automatically stay on rails even if the flag is not set explicitly. The CLI logs when auto-detection overrides the flag state.

### Build Metadata & `aav version`

- Every build stamps two ldflags into `internal/version`: the semantic version (`Version`) and UTC build date (`BuildDate`).
- `make build` derives defaults from `git describe --tags` (falling back to `dev`) and the current UTC time. Override them by setting `AAV_VERSION` and/or `AAV_BUILD_DATE` before invoking the target.
- GoReleaser already injects release metadata via the same variables, so published artifacts report the tag they were built from when you run `aav version`.
- The `version` subcommand prints both values so pipelines (or end users) can confirm which artifact they are running.

## Architecture

- **Business logic**: pure Go packages for branch mapping, label resolution, SemVer planning, and configuration. These packages do not perform I/O and are fully unit tested.
- **ADO client**: a thin wrapper over `github.com/microsoft/azure-devops-go-api/azuredevops/v7` that exposes the handful of Git operations we need (PR labels, ref listing, annotated tags). Substitutable via interfaces for tests.
- **CLI layer**: Cobra commands, env/flag resolution, and Zap logging that wire user intent into the business layer.

## Testing

| Scope | Command | Notes |
| --- | --- | --- |
| Unit tests | `go test ./...` | Covers business logic and service layers. Executed in CI. |
| Integration tests | `go test -tags=integration ./integration -count=1` | Hits live ADO resources using the `AAV_` environment variables described below. Not run by default or in CI. |

### Integration Test Environment

Set these variables to point at a safe ADO test repository before running with the `integration` build tag:

| Variable | Purpose |
| --- | --- |
| `AAV_ORG_URL` | Azure DevOps organization URL that hosts the repo under test |
| `AAV_PROJECT` | Project name containing that repository |
| `AAV_REPO` | Repository name used for temporary branches/tags |
| `AAV_TOKEN` | PAT or `System.AccessToken` with PR + tag permissions |
| `AAV_EXPECTED_BUMP` (optional) | Override the bump asserted by the workflow (`major`, `minor`, or `patch`); defaults to `minor` by using a `feature/` branch |
| `AAV_TARGET_BRANCH` (optional) | Base branch to branch from; defaults to `main` |
| `AAV_MANUAL_MERGE` (optional) | Set to `true` to pause so you can merge the PR manually |
| `AAV_GIT_AUTHOR_NAME` / `AAV_GIT_AUTHOR_EMAIL` (optional) | Commit identity for the temporary feature branch |
| `AAV_TAGGER_NAME` / `AAV_TAGGER_EMAIL` (optional) | Annotated tag identity overrides |
| `AAV_TAG_PREFIX` (optional) | Prepends text to created tags (set to `v` when matching legacy repos) |
| `AAV_BAD_COMMIT_SHA` (optional) | Commit that should not map to a PR; defaults to all zeros |
| `AAV_BAD_PR_ID` (optional) | Nonexistent PR ID for negative testing |
| `AAV_BRANCH_MAJOR_PREFIXES` / `AAV_BRANCH_MINOR_PREFIXES` / `AAV_BRANCH_PATCH_PREFIXES` (optional) | Override the branch-to-bump mapping the tests and CLI use; each env expects a comma-separated list (mirrors the CLI defaults) |

The tests call `go run ./cmd/aav ...` so they verify the built binary end-to-end. When the required `AAV_` variables are absent the tests automatically skip.

## Contributing

- Go 1.27.5+ is required (for standard library security patches). Run `make deps` to install dependencies and Go tools, then `make ci-local` to mirror CI locally.
- Keep Go modules tidy and run `go test ./...` before submitting changes.
- Follow the layered architecture: keep business logic separate from Azure SDK calls and CLI plumbing.
- Add unit tests alongside any new exported behavior. Mock the ADO client for service tests.
- For release engineering, see `RELEASE_GUIDE.md` and `RELEASE_*` Make targets.

## License

Apache License 2.0. See [LICENSE](LICENSE) for details.

## Configuration Files

- `.tool-versions` - mise versions for golang and pre-commit
- `tools/tools.go` - Development tool dependencies (gocyclo, golangci-lint, gosec, govulncheck)
- `.goreleaser.yml` - GoReleaser configuration for builds and releases
- `.github/workflows/ci.yml` - CI pipeline (tests, vet, linting, complexity, security)
- `.github/workflows/release.yml` - Release pipeline
- `.golangci.yml` - Linter configuration
- `.github/dependabot.yml` - Dependency update configuration
- `Dockerfile` - Multi-stage Docker build configuration
- `docker-compose.yml` - Local development environment
- `.pre-commit-config.yaml` - Pre-commit hooks configuration
- `.vscode/settings.json` - VS Code Go development settings
- `.vscode/extensions.json` - Recommended VS Code extensions
- `.env.example` - Environment variables template

## Development

### Development Tooling

We use **mise** for top-level ecosystems only (golang, pre-commit via `.tool-versions`). Go development tools (gocyclo, golangci-lint, gosec, govulncheck) are installed via the Makefile:

```bash
mise install          # Install golang and pre-commit from .tool-versions
make deps             # Download modules, verify, and install Go tools
```

Tools are tracked in `tools/tools.go` using the [standard Go pattern](https://go.dev/wiki/Modules#how-can-i-track-tool-dependencies-for-a-module): blank imports with `//go:build tools` so they are excluded from the application build. Versions are pinned in `go.mod`; `go install` (without `@version`) uses the module graph and any `replace` directives.

**Module cache issues:** If `go mod verify` fails with "dir has been modified", run `make deps-clean` to clear the cache, then `make deps` again. The `deps` target will also auto-retry after cleaning on verify failure.

#### Size and Security Impact

| Concern | Impact |
| --- | --- |
| **Application binary** | None. The tools package is excluded from builds (`//go:build tools`). Your shipped binary does not include gocyclo, golangci-lint, gosec, or govulncheck. |
| **Runtime attack surface** | None. The tools are separate executables used only in development and CI, not in production. |
| **go.sum / module cache** | Larger. Tool dependencies are downloaded and checksummed. This affects local dev and CI, not the released artifact. |
| **govulncheck output** | Runs with `-scan=symbol` and fails only on vulnerabilities reachable from `aav`'s symbol call graph (`tools/tools.go` is excluded from normal builds via `//go:build tools`). |

You are not inheriting the tools' security issues into your code—you are tracking their versions for reproducible development and CI.

### CI Checks

This project includes several CI checks:

- **Tests**: Unit tests with race detection and coverage
- **Vet**: `go vet` static analysis
- **Linting**: golangci-lint with multiple linters enabled
- **Cyclomatic Complexity**: gocyclo (`-over 30`)
- **Security**: Gosec security scanner and govulncheck (`-scan=symbol`)
- **Builds**: Cross-platform build verification
- **Dependencies**: Go mod tidy verification

All checks must pass before merging to main.

### Project Structure

```text
launch-ado-automatic-versioner/
├── cmd/aav/               # CLI entry point
├── internal/              # Private application code
│   ├── ado/               # Azure DevOps client
│   ├── cli/               # Cobra commands and flags
│   ├── config/            # Configuration resolution
│   ├── domain/            # Business logic (branchmap, bump, labels, prtitle, tagplan)
│   ├── pipeline/          # Azure Pipelines output helpers
│   ├── logging/           # Structured logging
│   ├── services/          # Service layer (inferbump, prlabel, tagging)
│   └── version/           # Build metadata
├── tools/                 # Development tool dependencies (tools.go)
├── integration/           # Integration tests
└── scripts/               # Build and setup scripts
```

### Docker Development

```bash
# Build and run with Docker
make docker-build
make docker-run

# Or use Docker Compose for local development
make docker-compose-up
make docker-compose-down
```

### Pre-commit Hooks

This project includes pre-commit hooks for code quality:

```bash
# Install pre-commit hooks
pre-commit install

# Run manually
pre-commit run --all-files

```
