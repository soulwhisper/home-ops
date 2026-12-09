# Talos operations

Talos nodes are immutable. Edit source machine configuration under
`infrastructure/talos/`, regenerate derived output, and never hand-edit
`clusterconfig/`. Read `.justfiles/talos.just` before bring-up work; it records
network pre-configuration and bootstrap ordering constraints.

Use `.mise.toml` and `infrastructure/talos/version.yaml` for the matching
`talosctl`, Talos, Kubernetes, and schematic versions.

## Machine-config changes

For live changes, use `talosctl patch machineconfig` with the smallest valid
YAML merge for the changed document and fields. Never replace the full machine
configuration with `talosctl apply-config` for a routine patch.

1. Patch one node at a time; concurrent applies contend for the node apply lock.
2. Always dry-run with an explicit patch payload first:

   ```bash
   talosctl patch machineconfig --dry-run --nodes <node> --patch-file <patch.yaml>
   ```

3. For `UnattendedInstallConfig`, patch that document's `installer.image` while
   preserving required siblings such as `provisioning.diskSelector.match`. Do
   not use the legacy `.machine.install` path.
4. Review the diff, name rollback, obtain confirmation, then apply and verify
   the target node.

Useful read-only checks:

```bash
talosctl -n <node> version
talosctl -n <node> dmesg | tail -50
talosctl -n <node> health
talosctl -n <node> diff
```

Never reset a node without explicit confirmation naming that node. There is no
undo. A reboot or reset that wedges may require physical/AMT intervention;
state that risk before starting.
