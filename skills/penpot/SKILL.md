---
name: penpot
description: Use and operate the self-hosted Penpot on orange at https://orange.tail1e65cd.ts.net/penpot/ - open and manage files, teams, fonts, and access tokens, import Figma documents and Apple UI kits with figpot, drive the dashboard UI through foxmcp when no CLI exists, and check or fix the docker-penpot service. Triggers on Penpot tasks like importing a Figma file into Penpot, adding SF fonts, minting a Penpot or Figma token, or the service being down.
compatibility: Needs orange reachable over the tailnet; service management, the RPC API, and figpot runs happen on orange. Dashboard and Figma UI steps need the foxmcp-driven Zen Browser on citrus.
---

# Penpot on orange

Self-hosted Penpot 2.19.5 behind the tailnet HTTPS entry point, deployed by
[hosts/orange/services/penpot](../../hosts/orange/services/penpot/default.nix)
as six `docker-penpot-*` containers. Registration is disabled; the
single profile and team were created from the backend container.

- URL: `https://orange.tail1e65cd.ts.net/penpot/` (nginx strips the `/penpot/` prefix; keep the trailing slash)
- Account: `keewai@orange.tail1e65cd.ts.net`, password in `~/figpot-apple-ios27/credentials.txt` on orange (mode 600). Change it in the dashboard on request; never print secrets into outputs.
- Team `Default` `b1f85a04-9b4a-8177-8009-060b1ba4e6b3`, project `Drafts` `b1f85a04-9b4a-8177-8009-060b1ba95b3d`
- Imported: `iOS and iPadOS 27 (Community)` `b1f85a04-9b4a-8177-8009-0612231bd36e`, a full figpot conversion of Apple's iOS 27 community kit (Figma key `mxybjZQSnxyTDGb5eLTUxg`, community file `1651309003795292092`)
- Team fonts installed: SF Pro Text, SF Pro Display, SF Pro Rounded, SF Compact Text, SF Compact Rounded
- Penpot personal access token (no expiry) in `~/figpot-apple-ios27/penpot-token.txt` on orange; the RPC API is `POST /penpot/api/main/methods/<command>` with header `Authorization: Token <token>` and transit-encoded JSON responses
- Admin Console is disabled: 2.19.5 cannot serve it under a subpath
- MCP endpoint: `/penpot/mcp`

## Route by request

- Open or hand off a file: the viewer URL is `/penpot/#/view?file-id=<uuid>`; the editor uses `/penpot/#/editor?file-id=<uuid>`. Both need a login session in the browser.
- Import or re-sync a Figma document: read [figpot-import.md](references/figpot-import.md). Figpot reads from Figma and pushes into Penpot; it never edits Figma.
- Dashboard-only steps (login, mint tokens, upload fonts): read [penpot-ui-automation.md](references/penpot-ui-automation.md). They drive Zen Browser on citrus through the foxmcp bridge in `scripts/`.
- Service health, container units, subpath or upgrade questions: read [service-operations.md](references/service-operations.md).
- NixOS changes to the deployment itself still go through the repository's AGENTS.md gates; this skill does not replace them.

## Boundaries

- Treat credentials, tokens, and the user's logged-in browser sessions as secrets: keep them in the 600-mode files named above, never echo them into outputs, and hand them over only to the user.
- Browser automation opens its own window on citrus and closes it when done; the user's own windows and tabs stay untouched.
- Creating accounts or reading the user's mail needs explicit authorization, even when a logged-in session makes it technically possible.
