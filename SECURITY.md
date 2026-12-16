# Security policy

## Supported versions

Only the latest published image tag receives fixes. Upgrade to the newest tag
before reporting a problem.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting ("Report a vulnerability")
on this repository rather than a public issue. Include the image tag, the
configuration you used (with secrets removed) and steps to reproduce.

## Deployment notes

The upstream LanguageTool HTTP server has **no authentication**. The defaults in
this image favor ease of use over security:

- `LT_PUBLIC=true` — listens on all container interfaces.
- `LT_ALLOW_ORIGIN=*` — permissive CORS.
- Plain HTTP on port `9876`.

That is fine for local/LAN use with `docker run`. For anything accessible from
outside, use the provided `docker-compose.yml`: it puts Caddy in front of
LanguageTool, exposes only ports 80/443, enables HTTPS automatically and sets
`LT_ALLOW_ORIGIN=false`.

Still recommended for any non-local deployment:

1. Use the Compose profile and point `LT_DOMAIN` to your public DNS record; keep
   ports 80/443 open so Let's Encrypt can issue and renew certificates.
2. Restrict network access with a firewall, VPN or your reverse proxy.
3. If a separate web portal calls the API, set `LT_ALLOW_ORIGIN` to that exact
   origin instead of `*`.
4. Limit `maxTextLength`, `maxTextHardLength` and `maxCheckTimeMillis` to values
   appropriate for your users to reduce abuse and resource exhaustion.
5. If you publish a built image, review `NOTICE.md` for third-party license
   obligations (notably LGPL-2.1+, CC BY-SA 3.0 for the fastText model and
   Apache-2.0 for Caddy in the Compose profile).
