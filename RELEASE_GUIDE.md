# Release Testing Guide

This guide helps you test the GoReleaser setup locally before pushing tags.

## Prerequisites

Install GoReleaser v2 via a package manager (matching the version configured in `.github/workflows/release.yml` when testing release parity) or see the [official GoReleaser installation guide](https://goreleaser.com/install/) for verified archives and Linux `.deb`/`.rpm` packages:
```bash
# mise (macOS / Linux — reads the version pinned in .github/workflows/release.yml)
GORELEASER_VER=$(awk '$1 == "version:" {sub(/^v/, "", $2); print $2; exit}' .github/workflows/release.yml)
mise use -g "goreleaser@${GORELEASER_VER}"

# Homebrew (macOS / Linux)
brew install goreleaser
```

## Local Testing

### 1. Validate Configuration
```bash
goreleaser check
```

### 2. Test Build (Snapshot Mode)
```bash
# Build without releasing (creates snapshot)
goreleaser build --snapshot --clean

# Check the dist/ folder for generated binaries
ls -la dist/
```

### 3. Test Release (Dry Run)
```bash
# Simulate a release without pushing
goreleaser release --snapshot --clean

# This creates:
# - Binaries in dist/
# - Archives
# - Checksums
# - Release notes
```

## Release Process

### 1. Create a Release Tag
Release tags must point to a commit on `main` (enforced by `.github/workflows/release.yml`). Repository tag rulesets restrict tag creation to repository administrators and prevent moving or deleting published tags.

```bash
# Ensure you're on main branch
git checkout main
git pull origin main

# Tag the release
git tag -a v2.0.0 -m "Release v2.0.0"

# Push the tag to trigger the release workflow
git push origin v2.0.0
```

### 2. Monitor the Release
- Go to GitHub Actions tab in your repository
- Watch the "Release" workflow:
  1. `Verify tag is on main` confirms the checked-out commit matches the tag and is an ancestor of `main`.
  2. GoReleaser builds artifacts and creates a **draft** release (`draft: true` in `.goreleaser.yml`).
  3. `actions/attest` signs the release archives and `checksums.txt` into `attestation.jsonl`.
  4. The final step uploads `attestation.jsonl`, appends a `Pipeline Pinning & Checksums` section (computed from `dist/checksums.txt`) to the draft release body, and publishes the draft (`gh release edit <tag> --notes-file dist/release-notes.md --draft=false`). If attestation, upload, checksum extraction, or release-notes generation fails, an unpublished draft remains on GitHub Releases rather than an incomplete live release.
- Check the Releases page to confirm the release is published with `attestation.jsonl` attached

### 3. Verify Release Artifacts
The release should include:
- Binary archives for each platform
- Checksums file (`checksums.txt`)
- Signed SLSA build provenance bundle (`attestation.jsonl`)
- Automated changelog
- Release notes (including copy-pasteable `Pipeline Pinning & Checksums`)

Verify both the SHA-256 digest and the published Sigstore bundle (`--bundle` requires no GitHub token or GitHub API call; full air-gapped verification also adds `--custom-trusted-root`):
```bash
shasum -a 256 -c --ignore-missing checksums.txt

gh attestation verify launch-ado-automatic-versioner_2.0.0_Linux_x86_64.tar.gz \
  --repo launchbynttdata/launch-ado-automatic-versioner \
  --signer-workflow launchbynttdata/launch-ado-automatic-versioner/.github/workflows/release.yml \
  --source-ref refs/tags/v2.0.0 \
  --deny-self-hosted-runners \
  --bundle attestation.jsonl
```

## Supported Platforms

The configuration builds for:
- Linux (amd64, arm64)
- macOS (amd64, arm64)
- Windows (amd64, arm64)

## Binary Names

Generated archives follow this pattern:
```
launch-ado-automatic-versioner_2.0.0_Darwin_arm64.tar.gz
launch-ado-automatic-versioner_2.0.0_Linux_x86_64.tar.gz
launch-ado-automatic-versioner_2.0.0_Windows_x86_64.tar.gz
```

## Troubleshooting

### Common Issues

1. **"No buildable Go source files"**
   - Ensure you have a `main.go` file in the root
   - Check that `go build ./` works locally

2. **"Template execution error"**
   - Check your `.goreleaser.yml` syntax
   - Run `goreleaser check` locally

3. **"Permission denied" on GitHub**
   - Ensure the workflow has `contents: write`, `id-token: write`, and `attestations: write` permissions
   - Check that `GITHUB_TOKEN` is properly configured

4. **Missing version information**
   - The ldflags in `.goreleaser.yml` inject version info
   - Test with `./launch-ado-automatic-versioner version` (or `--version`) after building

5. **Unpublished draft release after workflow failure**
   - GoReleaser creates the GitHub release as a draft (`replace_existing_draft: true`) and `.github/workflows/release.yml` only publishes it (`gh release edit <tag> --notes-file dist/release-notes.md --draft=false`) after `attestation.jsonl` uploads and `dist/release-notes.md` (with the extracted `Linux_x86_64` SHA-256 pin and checksums) is generated successfully
   - Inspect the failed attestation, upload, checksum-extraction, or release-notes step in GitHub Actions before re-running (avoid manually running bare `gh release edit <tag> --draft=false`, which would publish the draft without the appended pinning and checksum section); on re-run, `replace_existing_draft: true` automatically replaces the prior unpublished draft for that tag rather than creating a duplicate draft

### Debug Tips

1. **Test locally first**:
   ```bash
   goreleaser build --snapshot --clean
   ./dist/default_linux_amd64_v1/launch-ado-automatic-versioner version
   ```

2. **Check workflow logs** in GitHub Actions

3. **Validate tag format**: Use semantic versioning (v1.0.0, v1.0.0-beta.1, etc.)

## Version Management

### Semantic Versioning
- `v1.0.0` - Major release
- `v1.1.0` - Minor release
- `v1.1.1` - Patch release
- `v1.0.0-beta.1` - Pre-release
- `v1.0.0-rc.1` - Release candidate

### Tag Management
Pushed remote tags are immutable under repository tag protection. Only delete a local tag before pushing it to `origin`:

```bash
# List all tags
git tag

# Delete a local tag (before pushing)
git tag -d v1.0.0-rc.1
```
