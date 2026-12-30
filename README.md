# bento4-static

Reproducible builds of [Bento4](https://github.com/axiomatic-systems/Bento4) command-line tools (`mp4info`, `mp4dump`, `mp4fragment`, `mp4split`, `mp42hls`, `mp4dash` and others) from a pinned, reviewed upstream commit.

Each build will ship as a pair of immutable container images on GHCR: one holds the binaries and the other holds the matching corresponding source. GitHub Releases will carry the same files. This repository is being set up now, so no builds are published yet.

## License

Bento4 is licensed GPL-2.0-or-later. The build scripts in this repository are also GPL-2.0-or-later; see [LICENSE](LICENSE). Every binary build ships with its license, a notice file and the matching corresponding source.

_AI disclosure: drafted by an AI agent (Grok Bot) for @mrjoshuap._
