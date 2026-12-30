# Paired retention and pruning

`<tag>` and `<tag>-source` are one published unit. A binary image is never retained or deleted without its corresponding-source pair.

## Rules

- A binary tag and its `-source` pair are retained together. Neither image is deleted, pruned, or garbage-collected without the other.
- Keep at least the last 3 published builds, plus every build that MediaCMS references.
- This repository has no automated pruning job. Any deletion is a manual owner action on an exact list of pairs, never while referenced.
- [`scripts/check_pairs.sh`](../scripts/check_pairs.sh) is a dry-run report only. It lists binary tags whose `-source` pair is missing and `-source` tags whose binary is missing, and exits non-zero when a pair is incomplete. It never deletes, retags, or otherwise mutates GHCR.

## Manual deletion

If a pair must be removed:

1. Run `scripts/check_pairs.sh` and confirm the current pair set.
2. Confirm neither tag is referenced by MediaCMS and the pair is outside the last 3 published builds.
3. Delete both tags of that pair, and only those tags, from an exact written list.

Do not delete a binary tag while leaving its `-source` tag, or the reverse.
