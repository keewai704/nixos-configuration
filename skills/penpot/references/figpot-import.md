# Import a Figma document into Penpot with figpot

Figpot (`@betagouv/figpot` 2.x via `npx`) converts a Figma document and
pushes it into an existing Penpot file. Run it on orange. Under `--ci` it cannot
create the target file, it aborts on fonts or fills Penpot cannot represent, and
Figma's token dialog cannot grant every scope figpot wants, so the flow below
pre-solves each gate.

The iOS 27 import lives in `~/figpot-apple-ios27` on orange: `run-figpot.sh`,
`run-hydrate.sh`, `data/` (cached Figma tree, mappings, media), `credentials.txt`,
`penpot-token.txt`. Model new imports on that directory.

## Prerequisites

1. Figma read access: a personal access token from figma.com Settings, Security
   tab, New token, scopes `file_content:read file_metadata:read library_assets:read library_content:read team_library_content:read`.
   The REST API needs it in the `X-Figma-Token` header, not `Authorization: Bearer`.
   Tokens expire after a day: mint one per import through the UI automation
   reference, and store it in `~/figpot-apple-ios27/figma-token.txt` for the runner.
   Community files must first be opened through
   `https://www.figma.com/community/file/<id>/duplicate`; the resulting
   `/design/<key>/` URL contains the figpot source key.
2. Penpot access token: the dashboard Integrations screen (see the UI automation
   reference), or the stored no-expiry token in `~/figpot-apple-ios27/penpot-token.txt`.
3. A target file: POST `{"name": <name>, "projectId": <project-id>}` to
   `/penpot/api/main/methods/create-file` with `Authorization: Token <penpot token>`.
   Reuse Drafts `b1f85a04-9b4a-8177-8009-060b1ba95b3d` or create a project first.

## Run the sync

Export `FIGMA_ACCESS_TOKEN`, `PENPOT_BASE_URL=https://orange.tail1e65cd.ts.net/penpot`,
`PENPOT_ACCESS_TOKEN`, `PENPOT_USER_EMAIL`, `PENPOT_USER_PASSWORD`, then:

```
npx -y @betagouv/figpot document synchronize -d <figmaKey>:<penpotFileId> --ci --data-dir ./data
```

Reuse `./data` on retries with `--use-cached-figma-data`: the first full media
download of a large kit takes tens of minutes. Pushes are chunked (25 MB per
chunk by default); close every other tab viewing the target file during a push,
because a parallel tab's flush corrupts the revision comparison figpot polls.

## Gates and their fixes

- Fonts: figpot aborts naming the first missing variant, one family at a time.
  Check installed families first with `get-font-variants?team-id=<team>`.
  Map close families with `--replace-font-pattern '^SF Pro$:SF Pro Text'`-style
  rules (the iOS 27 kit also needs `'^SF Compact$:SF Compact Text'`); install
  new families through the dashboard fonts screen, per the UI automation
  reference. Apple families come from
  `https://devimages-cdn.apple.com/design/resources/download/SF-Pro.dmg` and
  `SF-Compact.dmg`: `dmg2img`, then `7zz` (nixpkgs `_7zip-zstd`) into the APFS
  volume and its pkg, then `cpio -idmu --no-absolute-filenames` on the pkg payload
  (SF-Pro's payload is a plain 070707 cpio; SF-Compact's is gzip first).
- `GRADIENT_ANGULAR` fills abort the sync. When they are only decorative wheels,
  exclude them with `--exclude-node-pattern '^Gradient$'` and note the loss.
- Negative auto-layout gaps (Apple kits use -2 to overlap elements) fail
  Penpot's params validation with a 400 on `update-file`, and
  `--no-server-validation` does NOT bypass that params check. Clamp the cached
  `data/documents/figma_<key>/tree.json` with `scripts/clamp-figma-gaps.py`, then
  rerun with `--use-cached-figma-data`.
- Figma variables need a `file_variables:read` scope the token dialog does not
  offer, so design tokens and per-frame variable mode overrides are skipped;
  theming in Penpot is document-wide, so imported kits open with no theme
  active.

## After the push

Figpot renames the target file to the Figma document name. Hydration then
finishes browser-level details: link `nixpkgs#chromium` into
`~/.cache/ms-playwright/chromium-*/chrome-linux64/chrome` and run the hydrate
subcommand under `nix shell nixpkgs#xvfb-run --command xvfb-run -a <runner>`
(Patchright launches a headed browser). Heavy pages can exceed the default
600 s per-page timeout; the content is already synced, so stopping there is
acceptable - record which pages stayed unhydrated.

Report to the user what was excluded, clamped, or skipped rather than claiming
a pixel-perfect copy: remote styles figpot cannot read stay unbound, local
component defects get emulated as remote components, and the exclusions above
apply.
