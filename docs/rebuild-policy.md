# Rebuild policy

Images are produced from [`pins/bento4.pin`](../pins/bento4.pin). Published tags are immutable.

## BUILD_NUMBER

`BUILD_NUMBER` starts at 1 for each Bento4 commit and goes up by one on every rebuild of that commit. A new upstream commit resets `BUILD_NUMBER` to 1. Pin changes go through reviewed pin pull requests.

## Tags

Production tags are `bento4-<version>-g<commit8>-build<N>-linux-<arch>` with a paired `<tag>-source` image. There is no `latest` tag and no other floating tag.

Dev rebuilds publish `bento4-<version>-g<commit8>-dev.<run_id>-linux-<arch>` and the paired `-source` tag to `ghcr.io/mrjoshuap-hq/bento4-static-dev`. Consumers must never pin dev tags.

## Publishing

[`.github/workflows/build.yml`](../.github/workflows/build.yml) starts a production build when `pins/bento4.pin` changes on `main`, and also accepts `workflow_dispatch`. Dispatch `reason` is required and is written to `BUILDINFO.json`. A pin-change push uses the reason `automatic production rebuild after pin change`.

- `dev: true` (the dispatch default) publishes to the `-dev` package.
- Production publishing is allowed only from `refs/heads/main` and uses the GitHub environment named `release`.
- Each architecture job also packages deterministic `<tag>.tar.gz` and `<tag>-source.tar.gz` archives. Dev tarballs are workflow artifacts only.
- After a successful production matrix, `release-draft` creates or updates a draft GitHub Release. The workflow never publishes that draft.

A workflow run fails if either target tag already exists in GHCR. Tags are never overwritten. Each architecture job builds and verifies the binary and the source bundle before pushing either image, then pushes the binary and then the source. If the source push fails, the job fails and reports the unpaired tag. Nothing is deleted.

## Pin changes

A new Bento4 commit or a rebuild of the current commit is adopted by updating `pins/bento4.pin` in a reviewed pull request, including `BUILD_NUMBER`. Floating names such as `master`, `HEAD`, and `latest` are never used as source pins or as published image tags.
