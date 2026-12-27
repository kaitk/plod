# Dependency pins

Prefer full commit hashes on work branches while related packages change together.
Push temporary branches as needed. Batch changes in each dependency before tagging it.

Only release tags may pin packages and Goose on `main`. Before pushing to `main`,
check the final imports and build pins, replace development hashes with tags and
test that combination. If a needed commit has no tag yet, keep the dependent
change on its branch. Local compiler overrides are fine.

Pushing to `main` does not require a release. Tag when consumers need a release.
Keep release examples on the published versions until then. Move pins when the
work needs a change. A newer tag alone requires no update.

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
`websocket.goose` and `tls.goose`. Check the spike READMEs when changing the
tested version. The quick start and `docs/tutorial/01-running.md` use the
published Plod and goose-http pair.

To find tags, use `git ls-remote --tags https://github.com/kaitk/goose-http 'v*'`
and compare versions numerically.
