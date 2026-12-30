# Rebuild policy

Images are produced from [`pins/bento4.pin`](../pins/bento4.pin). Published tags are immutable.

## BUILD_NUMBER

`BUILD_NUMBER` starts at 1 for each Bento4 commit and goes up by one on every rebuild of that commit. A new upstream commit resets `BUILD_NUMBER` to 1. Pin changes go through reviewed pin pull requests.

## Tags

Production tags are `bento4-<version>-g<commit8>-build<N>-linux-<arch>` with a paired `<tag>-source` image. There is no `latest` tag and no other floating tag.

Dev rebuilds publish `bento4-<version>-g<commit8>-dev.<run_id>-linux-<arch>` and the paired `-source` tag to `ghcr.io/mrjoshuap-hq/bento4-static-dev`. Consumers must never pin dev tags.

## Publishing

[`.github/workflows/build.yml`](../.github/workflows/build.yml) is `workflow_dispatch` only. `reason` is required and is written to `BUILDINFO.json`.

- `dev: true` (the default) publishes to the `-dev` package.
- `dev: false` publishes production tags and is allowed only from `refs/heads/main`. Non-dev publishing uses the GitHub environment named `release`.

A workflow run fails if either target tag already exists in GHCR. Tags are never overwritten. Each architecture job builds and verifies the binary and the source bundle before pushing either image, then pushes the binary and then the source. If the source push fails, the job fails and reports the unpaired tag. Nothing is deleted.

## Pin changes

A new Bento4 commit or a rebuild of the current commit is adopted by updating `pins/bento4.pin` in a reviewed pull request, including `BUILD_NUMBER`. Floating names such as `master`, `HEAD`, and `latest` are never used as source pins or as published image tags.
