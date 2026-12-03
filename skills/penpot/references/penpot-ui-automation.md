# Drive the Penpot and Figma UI through foxmcp

Penpot has no CLI for login, token minting, or font upload, and Figma steps
need a logged-in session. Both UIs are driven through Zen Browser on citrus
with the foxmcp extension; orange reaches it over ssh through
`scripts/foxmcp-bridge.py`:

```
python3 scripts/foxmcp-bridge.py &
curl -s http://127.0.0.1:8765/status
```

The bridge listens on 127.0.0.1:8765: GET `/status` reports initialization and
the tool list, POST `/call` with `{"tool": <name>, "args": {...}}` forwards one
call. It resolves the foxmcp binary on citrus itself (PATH, then the
`~/.claude.json` `mcpServers.foxmcp.command` entry), so nix store-path churn is
harmless. Write JSON payloads to a file and `curl -d @file`; inline quoting on the
command line breaks.

## foxmcp v1.7 contract

- Call `profiles_list` first; every tool takes its integer `profile_id`.
  Reconnects bump the id, so on "not connected" errors call `profiles_list`
  again right before the next action and use the fresh id.
- Window and tab tools take `window_id` / `tab_id`. Open a NEW window for
  automation and close it when done; never touch the user's own windows or tabs.
- `content_execute_script` runs JS in the page (argument name `code`) and returns
  the last expression. There is no wait tool (poll with sleep between calls)
  and no mouse tool (click via `element.click()` in page JS).
- File upload is two-step: `content_load_file` stages one file (handle expires
  after 300 s, navigation destroys handles), then
  `content_execute_predefined` with script name `set-file-input.py` and
  `script_args` `["<file_id>", "<css selector>"]` loads it into the page's
  input. Page JS cannot reach `globalThis.foxmcpFiles`.

## Penpot dashboard specifics

- React inputs ignore plain `el.value =` assignment. Use the native setter:
  ```
  const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set;
  set.call(el, "text");
  el.dispatchEvent(new Event("input", { bubbles: true }));
  ```
- Log in at the `/penpot/` root with the credentials file. An onboarding
  survey modal appears even for preconfigured profiles; it does not block the
  sidebar, and its dropdown is a custom div, not a native select.
- Access tokens: profile pill, Your account, Integrations tab, CREATE NEW ACCESS
  TOKEN. The dialog's own submit is the LAST matching button in the DOM. The
  token shows once; save it with `install -m 600`.
- Fonts: `?screen=dashboard-fonts&team-id=<team>`, hidden multi-file input
  `#font-upload`. Stage every OTF with the two-step upload, then click UPLOAD
  ALL; a batch drains over roughly ten minutes. Server-side failures show as
  "could not be loaded": see [service-operations.md](service-operations.md)
  for the assets-dir ownership cause.
- RPC checks: `POST /penpot/api/main/methods/<command>` with
  `Authorization: Token <token>`. Responses are transit-encoded
  (`["^ ", "~:key", value, ...]` with `^N` back-references), so count or
  parse them accordingly, not with naive substring matching.

## Figma specifics

- Google SSO buttons require trusted clicks. Automated login uses the redirect
  flow: from a figma.com page set
  `document.cookie = "__Host-google_sso_temp=" + encodeURIComponent(JSON.stringify({apiUrl: "/api/session/google_auth/signin", redirectPath: <target>})) + "; path=/; Secure"`,
  then navigate to
  `https://www.figma.com/start_google_sso?should_use_redirect_instead=1` and
  pick the `[data-identifier]` account on the Google chooser.
- A community file becomes readable through
  `https://www.figma.com/community/file/<id>/duplicate`; there is no duplicate
  API. The button in the page ignores synthetic clicks, but the URL works.
- The personal access token dialog's name field is `input#name`; tick the read
  scopes, generate, and read the `figd_` value from the page text once. It
  expires in a day.
- A stalled logged-in Figma tab that never finishes loading is a client-side
  render failure: open a fresh tab instead of debugging it.
