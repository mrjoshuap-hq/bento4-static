# bento4-static

Reproducible Linux builds of [Bento4](https://github.com/axiomatic-systems/Bento4) command-line tools from one pinned upstream commit.

## What this repository builds

This repository builds Bento4 `1.6.0.0` from commit `ebe3afb759a9036a2d5fc1c2458d19a74d0e6eb2`. The source tarball is fetched from GitHub codeload, checked against a pinned SHA-256, and compared with that commit's tracked tree before CMake builds the 26 compiled apps. The Python wrappers `mp4dash`, `mp4dashclone`, and `mp4hls` and the upstream `utils/*.py` scripts are copied unchanged into the output layout. Those wrappers need `bash` and `python3` at runtime.

The current pin is [`pins/bento4.pin`](pins/bento4.pin). Floating names such as `master`, `HEAD`, and branch names are never used as source pins.

Native Linux builds run on `linux/amd64` and `linux/arm64`. Pull-request checks compile and verify those builds, assemble the binary and corresponding-source payloads, package deterministic tarballs, and upload artifacts. A push to `main` that changes [`pins/bento4.pin`](pins/bento4.pin) starts a production build that waits on the `release` environment. `workflow_dispatch` remains available; `dev` defaults to `true`. Merging a pull request that does not change the pin publishes nothing. Production runs create a draft GitHub Release and never publish it.

## Tags

Each Linux architecture uses this scheme, with a paired corresponding-source tag:

| Platform | Production binary tag | Production corresponding-source tag |
| --- | --- | --- |
| `linux/amd64` | `bento4-<version>-g<commit8>-build<N>-linux-amd64` | `bento4-<version>-g<commit8>-build<N>-linux-amd64-source` |
| `linux/arm64` | `bento4-<version>-g<commit8>-build<N>-linux-arm64` | `bento4-<version>-g<commit8>-build<N>-linux-arm64-source` |

For the current pin that is `bento4-1.6.0.0-gebe3afb7-build1-linux-<arch>` and the matching `-source` tag. `<N>` is `BUILD_NUMBER` from the pin file. Dev tags use `bento4-<version>-g<commit8>-dev.<run_id>-linux-<arch>` on `ghcr.io/mrjoshuap-hq/bento4-static-dev`. There is no `latest` tag.

Production images are published to `ghcr.io/mrjoshuap-hq/bento4-static`. Rebuild and retention rules are in [`docs/rebuild-policy.md`](docs/rebuild-policy.md) and [`docs/retention.md`](docs/retention.md).

## Pin by digest

Consumers should pin by digest, not by tag:

```bash
docker pull ghcr.io/mrjoshuap-hq/bento4-static@sha256:<digest>
```

Record the digest of both the binary image and its `-source` pair.

## Local build

```bash
bash scripts/validate_selfbuild_pins.sh
bash scripts/fetch_sources.sh
bash scripts/build_bento4.sh linux/amd64
bash scripts/verify_bento4.sh linux/amd64
```

Use `linux/arm64` on a native aarch64 host. Cross-compiling and QEMU are not supported.

## License

Bento4 is dual-licensed. The binaries built here are distributed under Bento4's GPL option (`GPL-2.0-or-later`), not the commercial license. See [`NOTICE`](NOTICE) for the pin, the source SHA-256, and where corresponding source is published.

The build scripts in this repository are GPL-2.0-or-later; see [LICENSE](LICENSE). Every binary build ships with its license texts, including the upstream Bento4 license, third-party notices, and the GCC Runtime Library Exception.

_AI disclosure: drafted by an AI agent (Grok Bot) for @mrjoshuap._
