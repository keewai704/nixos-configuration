# Operate the Penpot service on orange

The deployment lives in
[hosts/orange/services/penpot](../../../hosts/orange/services/penpot/default.nix):
docker backend, six containers (frontend, backend, postgres, exporter, mcp)
pinned by `penpotVersion` on a dedicated docker network, secret key from
1Password through OpNix, and the nginx subpath route.

## Health

- Units: `systemctl is-active docker-penpot-<name>` for frontend, backend,
  postgres, valkey, exporter, mcp; `docker logs penpot-backend` for the app
  side. `systemctl --failed` for the global picture.
- Entrypoint: `https://orange.tail1e65cd.ts.net/penpot/` must answer 200. A 502
  means frontend or backend trouble; `/penpot` without the slash 308-redirects
  to it by design.

## Deployment facts that look like bugs

- The backend container runs as uid/gid 1001, so the
  `/var/lib/penpot/assets` bind mount must be owned by `1001:1001`; the
  module's tmpfiles entry keeps it that way. Root ownership surfaces as java
  `AccessDeniedException` on `upload-chunk` with 500s at the frontend, which
  breaks font and media uploads until reowned.
- First-boot image pulls take tens of minutes; the generated units carry
  relaxed start limits (burst 60 per 1800 s, RestartSec 5 s) so pull races do
  not kill containers into start-limit-hit. A unit stuck during a pull is
  usually still working: check `docker pull` progress before restarting.
- 2.19.5 has no internal subpath rewrite: nginx forwards `/penpot/` stripped
  (`mkProxyLocation` with path `"/"`) while `PENPOT_PUBLIC_URI` keeps the
  trailing slash `https://orange.tail1e65cd.ts.net/penpot/`. Forwarding the
  prefix unchanged yields 502s.
- The Admin Console hard-checks that its URL pathname is exactly
  `/admin-console/`, which the public-URI prefixing breaks, so it is disabled
  (`disable-admin-console` flag, empty `PENPOT_ADMIN_CONSOLE_URI`). Revisit
  when 2.20 ships subpath support, and upgrade frontend and admin-console
  images together when re-enabling it.
- `PENPOT_HTTP_SERVER_MAX_BODY_SIZE` is raised to 367 MB so figpot's 25 MB
  default chunks are never the limit.
- Registration is closed. Create profiles with
  `sudo docker exec penpot-backend python3 manage.py create-profile --email <email> --password <password> --fullname <name> --skip-tutorial --skip-walkthrough`.
- The exporter renders thumbnails and PDFs headlessly through the frontend's
  internal URI; the mcp container serves `/penpot/mcp`.

## Changes and upgrades

Bumping `penpotVersion` changes the container images; `nixos-rebuild test`
activates them and the switch can pull images for minutes again. Keep the
frontend and admin-console pair on the same version line, and re-check the
subpath behavior on any 2.20+ upgrade before re-enabling the Admin Console.
Repository changes go through the AGENTS.md gates, including the
recording-status and backup-timer checks around activation.
