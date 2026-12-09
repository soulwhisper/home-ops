# Application archiving

`kubernetes/` is the only reconciled tree. Archive with `git mv`; do not delete
the manifests.

1. Move `kubernetes/apps/<namespace>/<app-path>` to
   `.archived/kubernetes/<namespace-without-apps-or-system>/<app-path>`, keeping
   grouping directories. For example,
   `servitor-apps/mcp/smarthome` becomes
   `.archived/kubernetes/servitor/mcp/smarthome`, and
   `monitoring-system/headlamp` becomes
   `.archived/kubernetes/monitoring/headlamp`.
2. Remove the application's `ks.yaml` from the nearest `kustomization.yaml`
   that lists it. For `servitor-apps/mcp/<app>`, that is
   `kubernetes/apps/servitor-apps/mcp/kustomization.yaml`, not the namespace
   root. Add a replacement there if one lands in the same change.
3. Keep every archived `ks.yaml` byte-identical, including `spec.path`. The
   canonical `kubernetes/apps/...` path is inert because Flux never reads
   `.archived/`.
4. Move the application's Authentik blueprint from
   `kubernetes/apps/security-system/authentik/app/blueprints/{core,forward,oidc}/<app>.yaml`
   to
   `.archived/kubernetes/security/authentik/blueprints/{core,forward,oidc}/<app>.yaml`,
   preserving the shared blueprint-type grouping. Remove it from the Authentik
   `kustomization.yaml` and the HelmRelease `blueprints.secrets` list when
   mounted. For forward-auth applications, also remove the provider from
   `blueprints/core/outpost-proxy.yaml`.
5. Delete active-only assets the application referenced, such as Homepage icons
   and their `kustomization.yaml` entries.
6. Add one row to `.archived/README.md` with the path, identity, and archive
   reason. Update counts and namespace rows in `docs/application/catalog.md`
   and `docs/infrastructure/kubernetes.md`.
7. Remove the application from active architecture docs, decisions, resource
   baselines, and active `ks.yaml` `dependsOn` entries.
8. Do not add an ignore file, kubeconform exclusion, or Renovate rule for the
   archived path. `.archived/` is already outside Flux, flate, and the
   `^kubernetes/` hooks. If an archived application is replaced by a native
   resource, add that resource under `kubernetes/apps/` in the same change.
9. Verify with `flate test all --base main`, yamllint/kubeconform on changed
   manifests, and a server-side dry-run for cluster-scoped resources.
