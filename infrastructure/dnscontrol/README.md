# DNSControl — Synology PowerDNS

`dnsconfig.js` manages `homelab.internal` and the internal view of `noirprime.com`.
Run DNSControl from a workstation on VLAN 100. ExternalDNS publishes Kubernetes
records to `noirprime.com`; `IGNORE_EXTERNAL_DNS("k8s-int.")` preserves its RRsets
and TXT ownership records.

## Publish records

After Doco-CD starts PowerDNS, run from the repo root on VLAN 100. The NAS
binds the API directly to its LAN IP so PowerDNS can enforce the VLAN 100
source ACL. DNSControl and ExternalDNS use the same 1Password field, which must
match `api-key` in [`powerdns.sops.conf`](../synology/powerdns/powerdns.sops.conf).
The API key is sent over HTTP; use this endpoint only on the trusted LAN.

```shell
export PDNS_API_KEY=op://DevOps/dns-keys/powerdns
cd infrastructure/dnscontrol

dnscontrol check

# First publish, create both zones and apply their static records.
op run -- dnscontrol push

# For subsequent changes, preview and apply without creating any zones.
op run -- dnscontrol preview --no-populate
op run -- dnscontrol push --no-populate
```

Update the private apex MX and SPF records when their
Cloudflare public counterparts change.

## Clean up Kubernetes records and publish static names

Use this step instead of the normal update when retiring Kubernetes names or
moving them to a static host. Remove the old route or Service hostname first:
an active source can reclaim the name. `dsh` and `tavern` belong to Caddy on
`nix-ops`, not the Kubernetes gateway or an AdGuard rewrite.

From this directory with `PDNS_API_KEY` set as above:

```shell
op run -- python3 cleanup.py
```

Review the DNSControl preview before typing `noirprime.com`. Press Enter to
cancel. The cleanup deletes **all** `home-ops` ownership TXT records under
`k8s-int.` and their A, AAAA or CNAME sets in this private zone, including
active names. It publishes the static records from `dnsconfig.js` in the
same DNSControl run. Unrelated undeclared records are not cleanup targets.
No Kubernetes API call or controller restart is needed.

The planner checks the full inventory before interpreting ownership. For
example, `k8s-int.a-api` can mark the A record for `api` or the legacy
hostname `a-api`. If both exist, cleanup stops. Verify and resolve the
ownership conflict before trying again.

ExternalDNS republishes active names on its next normal pass. Plan for an
interruption and negative caching during that interval. Check both PowerDNS
and the router after the refresh: the two static names must each return only
`10.10.0.200` with no ownership TXT, an active Kubernetes name must resolve
again with its TXT, and retired names must stay absent. Use a normal preview
for subsequent updates, not another cleanup.

The private `before.tsv` snapshot printed by the command records the previous
values and TTLs. Keep it outside Git. If a push fails, inspect the current
zone first: deletes and additions are separate batches. To roll back, revert
the static declarations and restore only affected RRsets and their TXT
ownership from that snapshot after reviewing the recovery diff. Do not
overwrite records that have since been republished.

## Editor type hints

Run `dnscontrol write-types` in `infrastructure/dnscontrol` to generate
`types-dnscontrol.d.ts` for the editor's JavaScript checks.
