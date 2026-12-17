# Working in this repository

This is `ratchethq/underlay`, a fork of `seg6/underlay` that is expected
to diverge. It adds a second guest (Fedora Hummingbird,
[docs/hummingbird.md](docs/hummingbird.md)) and host features of its own.

## Remotes

| Remote | Repository | Use |
|---|---|---|
| `origin` | `ratchethq/underlay` | Ours. Fetch and push. |
| `upstream` | `seg6/underlay` | Read only. Never push to it. |

## Branches

- `main` follows `upstream/main` and nothing else. It carries none of
  our work. Never commit to it: move it on with
  `git merge --ff-only upstream/main`, then push it to `origin`.
- `develop` is what we build and run: upstream plus everything of ours.
  Do not commit to it directly.
- Work on `feature/<descriptive-name>`, branched from `develop`.
- When the work is done and checked, push the branch to `origin`, merge
  it into `develop`, and switch back to `develop`.
- A change meant for upstream is branched from `main`, not `develop`, so
  that its pull request carries only that change.
- Push only when asked.

## Commits

- One coherent change per commit, and only the files that belong to it.
- The message says what was wrong or what is now true, after the area it
  touches: `guest: ...`, `host: ...`, `dist: ...`, `docs: ...`.
- No `Co-Authored-By` lines and no AI attribution.

## Taking changes from upstream

Merge, do not rebase: `develop` is published.

```sh
git fetch upstream
git switch main && git merge --ff-only upstream/main
git switch -c feature/upstream-YYYY-MM-DD develop
git merge main
```

Then, before merging the branch into `develop`:

1. Resolve conflicts in favour of keeping both behaviours. Where that is
   not possible, stop and ask.
2. Build the host: `vendor/build.sh` if `patches/` or `vendor/` changed,
   then `dist/dev-build.sh`.
3. Run `cargo test`, `cargo clippy --workspace --all-targets -- -D warnings`
   and `cargo fmt --all --check`.
4. If the merge touched `guest/underlay-guest`, `guest/underlay-agent` or
   `guest/kernel`, rebuild the Hummingbird image
   (`guest/hummingbird/build.sh`) and boot it. Its Containerfile copies
   from those directories, so a change there can break the image without
   any conflict. If a kernel patch no longer applies, rebase it into a new
   `guest/hummingbird/kmod/series-X.Y` directory.

Take upstream often; small merges conflict in small ways.

## Keeping the divergence small

- Put what is ours in new files where that is possible, rather than in
  edits spread through upstream's files.
- A fix to upstream's own code is worth offering upstream. Once it is
  accepted there, it leaves our diff.
- When upstream has taken something of ours, take its version back
  whole, even where it was renamed or reworked. Keeping ours beside it
  is divergence for nothing, and the next merge pays for it twice.
- Keep the Arch guest working. The Hummingbird guest adapts on its own
  side (`guest/hummingbird/`) and does not change the Arch guest's files.

## Checks are not weakened to pass

Keep `bootc container lint`, `patch -F0` in
`guest/hummingbird/kmod/build-kmods.sh`, and `set -e`. Find the cause of
a failure before changing anything, and fix one failure at a time.

## Reporting

Say what ran, what failed and why, what changed, and what is still
unverified. Do not say that something works unless it was run and seen
to work.
