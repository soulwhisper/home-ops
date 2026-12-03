# Application Authentication

## OIDC via Authentik

1 application uses Authentik OIDC for SSO, managed declaratively via Blueprints (ConfigMap + Secret).

| App     | OIDC Provider | Notes         |
| ------- | :-----------: | ------------- |
| Forgejo |   Authentik   | SSO-protected |

New OIDC apps are added by creating a Blueprint Secret (`authentik-blueprints-oidc-<name>`) and referencing it in the Authentik HelmRelease.

## Built-in Authentication

These apps use their own authentication — no OIDC needed:

| App                 | Auth Method                               |
| ------------------- | ----------------------------------------- |
| DiceFrame           | 1Password-backed access password         |
| Hindsight (NAS)     | Bearer API key — `Authorization: Bearer <key>` on REST and MCP |
| Rook-Ceph Dashboard | Built-in auth (or SAML2 via manual setup) |

Hindsight left the cluster in 2026-11 and no longer uses forward auth: the
self-hosted engine runs with `HINDSIGHT_API_TENANT_EXTENSION=ApiKeyTenantExtension`
and validates `HINDSIGHT_API_TENANT_API_KEY` (sops env, one key for both REST and
MCP, no per-consumer split). A missing or wrong key is `401`; the endpoint is
plain HTTP on the LAN, so the NAS firewall stays as a second boundary.

TrendRadar runs on the NAS without an application login. Its report UI is plain
HTTP on `10.10.0.100:8301`; restrict it to the trusted LAN/VPN and do not forward
that port to untrusted networks.

DiceFrame has one shared owner access password and no named user accounts. Guests join games through per-game invite/share links. The password comes from the `diceframe` 1Password item (`TRPG_ACCESS_TOKEN`), so changing it in the UI is overridden on restart.

## Forward Auth (embedded outpost)

Apps without built-in auth sit behind the authentik embedded outpost via `components/authentik` (ext-authz TrafficPolicy + `/outpost.goauthentik.io` route). Current consumers include Covel, Homepage, Open WebUI, Trendradar, Cilium/Hubble, Agent Gateway, VictoriaLogs, VictoriaTraces, VictoriaMetrics, and AlertManager. Adding one takes **two** blueprint changes — both are required:

1. `blueprints/forward/<app>.yaml` — creates the app's `forward_domain` proxy provider (`external_host` = app URL, `cookie_domain: noirprime.com`).
2. `blueprints/core/outpost-proxy.yaml` — bind the new provider to the Embedded Outpost's `providers` list. The outpost maps host → provider via `x-forwarded-host`; an unbound provider makes the outpost fall back to an arbitrary bound provider, so logins redirect to a *different* app's domain.

The outpost route and TrafficPolicy are injected per-app by the kustomize component; no per-app wiring is needed beyond the flux `components:` entry and `APP_HOST` substitution.

## Rook-Ceph SAML2 (Manual)

If SAML2 SSO is needed for the Ceph dashboard:

```shell
openssl req -new -nodes -x509 \
  -subj "/O=Rook/CN=rook-ceph-mgr-dashboard.storage-system.svc.cluster.local" \
  -addext "subjectAltName=DNS:rook-ceph-mgr-dashboard.storage-system.svc.cluster.local" \
  -days 3650 -keyout dashboard.key -out dashboard.crt

kubectl -n storage-system create secret generic rook-ceph-dashboard-ca \
  --from-file=ca.crt=dashboard.crt

CERT=$(cat dashboard.crt) && kubectl rook-ceph ceph config-key set mgr/dashboard/crt "$CERT"
KEY=$(cat dashboard.key) && kubectl rook-ceph ceph config-key set mgr/dashboard/key "$KEY"

kubectl rook-ceph ceph mgr module disable dashboard
kubectl rook-ceph ceph mgr module enable dashboard

kubectl rook-ceph ceph dashboard sso setup saml2 \
  "https://rook.noirprime.com" \
  "https://auth.noirprime.com/application/saml/rook-ceph/metadata/" \
  "username"
```
