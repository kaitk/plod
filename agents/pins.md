# Dependency pins

Keep existing pins while they meet the task's needs. For unreleased changes,
a work branch can pin a full commit hash to avoid tagging every iteration.

Before pushing to `main`, verify that package and compiler pins use release
tags and test that combination. A push to `main` does not require a release.
Update release examples when publishing.

## Goose

Check releases with `gh release list -R aardappel/goose --limit 3`. For a temporary
build, set `GOOSE_COMMIT` or use `goose_commit` in `scripts/goose.sh` on a branch.
Leave `goose_commit` empty on `main`.

When changing the release, update `goose_release` and the archive SHA-256 sums in
`scripts/goose.sh`. Get the digests with

```sh
gh api repos/aardappel/goose/releases/tags/<tag> -q '.assets[] | "\(.name) \(.digest)"'
```

For a compiler upgrade, run `scripts/test.sh`, review the spike results and
update their verdicts, the setup in `docs/development.md` and the links in
`agents/goose.md`.

## The goose-http pin

The import in `plod.goose` selects goose-http. Use `scripts/move-http-pin.sh REF`
with a full hash or a tag to update imports together. Match goose-compress,
goose-hash and goose-tls to the references in goose-http's `compression.goose`,
`websocket.goose` and `tls.goose`. `https.goose` selects goose-acme, which must
import the same goose-http, goose-tls and goose-hash. Check the spike READMEs when changing the
tested version. The quick start and `docs/tutorial/01-running.md` use the
published Plod and goose-http pair.

To find tags, use `git ls-remote --tags https://github.com/kaitk/goose-http 'v*'`
and compare versions numerically.
