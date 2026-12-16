# Magpie sharing service

Online sharing is off by default in both the app and the service. No endpoint or publishing invitation ships with Magpie. Readers need no account or app. File sharing and the offline starter packs work independently.

## Verify without deployment

Run `python3 -B -m unittest -v test_app.py` from this directory using Python 3.11 or later. Tests use temporary SQLite databases and a short-lived loopback listener. They do not need real credentials or a running service.

## Run locally

For local server development only, set `MAGPIE_SHARING_ENABLED=1` and provide a random invitation secret through `MAGPIE_PUBLISH_KEY` before running `python3 app.py`. Development listens only on `127.0.0.1:8787`. With sharing disabled the development command exits before listening. The iOS client accepts HTTPS origins only. Never commit secrets.

## Deploy

Deployment is a separate, manual operation. Build the included Dockerfile. Supply these environment variables through your hosting provider's secret/configuration UI:

- `MAGPIE_SHARING_ENABLED` must be explicitly set to `1` or all routes return 503.
- `MAGPIE_PUBLIC_URL`: the final HTTPS origin, e.g. `https://words.example.com` (no trailing path).
- `MAGPIE_PUBLISH_KEY`: a random 32-byte or longer invitation secret. It grants publishing access. Limit distribution to beta testers. Readers don't need it.
- `MAGPIE_DB`: `/data/packs.sqlite3` in the container.

Mount a persistent volume at `/data` to preserve collections across redeployments. Route HTTPS to port 8787 with your hosting provider's TLS reverse proxy. Enforce a 2 MB request limit and rate limiting at that proxy, set request timeouts, and back up SQLite with its online backup API. Keep Authorization headers and unlisted URL paths out of logs. Restrict deployment/admin access to the owner.

## In the app

Open Review → My packs → Online sharing. Enter a trusted HTTPS origin with no path and choose Enable online sharing. Browsing public packs requires no invitation. The catalog loads only when opened. To publish, supply the invitation when enabling. Invitations and per-link revocation tokens are stored in the iOS Keychain for the configured origin on this device. Turning sharing off removes the invitation and leaves previously published links active. Reconnect to the same origin to revoke individual links. Revocation tokens cannot be recovered on another device.

This beta uses a shared invitation. Keep the invitation limited to testers. Add individual accounts, quotas and abuse reporting before opening publication to everyone.

Publish a folder using its Share action. Unlisted collections are accessible to anyone with their random URL, but excluded from the catalog. A public submission also needs operator approval before appearing in the catalog. Revoking a URL leaves previously downloaded copies intact. Revoke links before losing access to the publishing device.

For a public submission, inspect the words, title, introduction and author first. Then, on the server, run `python3 moderate.py COLLECTION_ID approve`. Use `hide` to remove it from the public catalog while keeping the sharing URL active. The creator can revoke the URL from the app.

## API

- `GET /health` — health check.
- `POST /api/packs` — Use `Authorization: Bearer INVITATION` and send JSON `{ "pack": { "version": 1, "title": "...", "summary": "...", "author": "...", "words": [...] }, "visibility": "unlisted" }`. Visibility can be `public`. Returns URL and private revocation token.
- `GET /p/ID` — escaped HTML preview, readable without installing Magpie.
- `GET /download/ID` — `.magpie` attachment. Open with Magpie for preview, bookmark or selected import.
- `GET /api/packs/ID` — collection JSON.
- `GET /api/packs` — up to 30 approved public collections, no popularity counters.
- `DELETE /api/packs/ID` — `Authorization: Bearer REVOCATION_TOKEN`.

Only documented content fields are stored. The service ignores extra fields such as coordinates and review statistics. Check the words and examples for sensitive text before sharing. SQLite stores only a SHA-256 hash of the revocation token. Web previews send no-store, no-referrer and content-security-policy headers. Initial publishing is limited to 60 requests/hour across the beta service. This service does not proxy Claude or hold its key.

## Verification and remaining deployment work

Unit tests cover invitation enforcement, validation, private field removal, HTML escaping, download, catalog approval, revocation, and the publishing limit. Deploying requires an actual hosting destination, TLS origin and persistent storage. Neither a public URL nor universal-link domain association is assumed by this repository. Installed-app opening currently uses the downloaded `.magpie` file and iOS's Open in Magpie action.
