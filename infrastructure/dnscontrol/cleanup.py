"""Preview and publish the private zone without its Kubernetes-owned records."""

import json
import re
import subprocess
import tempfile
from pathlib import Path

ZONE = "noirprime.com"
HERE = Path(__file__).resolve().parent


def inventory():
  data = subprocess.check_output(
    ["dnscontrol", "get-zones", "--format=tsv", "powerdns", ZONE], cwd=HERE, text=True
  )
  return sorted(data.splitlines())


def cleanup_plan(config, rows):
  zone, = (d for d in config["domains"] if d["name"] == ZONE)
  prefix = zone["external_dns_prefix"]
  if prefix != "k8s-int." or not zone["ignore_external_dns"]:
    raise SystemExit("Unexpected ExternalDNS ownership configuration")

  owned = set()
  records = {}
  for row in rows:
    fqdn, name, ttl, rrclass, kind, value = row.split("\t")
    expected = ZONE if name == "@" else f"{name}.{ZONE}"
    if fqdn.rstrip(".") != expected or rrclass != "IN":
      raise SystemExit("Unexpected DNSControl inventory row")
    key = name, kind
    if kind == "TXT" and name.startswith(prefix):
      fields = value.split(",")
      owners = [f for f in fields if f.startswith("external-dns/owner=")]
      if "heritage=external-dns" not in fields or owners != ["external-dns/owner=home-ops"]:
        raise SystemExit(f"Unexpected ownership at {fqdn}; refusing cleanup")
      owned.add(key)
      label = name.removeprefix(prefix)
      typed = re.fullmatch(r"(aaaa|a|cname)[.-](.+)", label)
      if typed:
        owned.add((typed[2], typed[1].upper()))
      elif label and label != "@":
        # Legacy TXT labels have no record type.
        owned.update((label, t) for t in ("A", "AAAA", "CNAME"))
      value = json.dumps(value)
    # DNSControl matches an absence by name and type, not individual values.
    records[key] = dict(name=name, type=kind, ttl=int(ttl), rdata=value)

  static = {(r["name"], r["type"]) for r in zone["records"]}
  # Keep unmarked sets. Static sets are replaced from the DSL, never appended.
  zone["ignore_external_dns"] = False
  zone["keepunknown"] = True
  zone["recordsabsent"] = [r for k, r in records.items() if k in owned and k not in static]
  config["domains"] = [zone]
  return config


def main():
  # Preview and push normalize the IR. Normalizing twice turns absolute NS names
  # into relative names and appends the private zone a second time.
  config = json.loads(subprocess.check_output(["dnscontrol", "print-ir", "--raw"], cwd=HERE))
  before = inventory()
  plan = cleanup_plan(config, before)
  directory = Path(tempfile.mkdtemp(prefix="dnscontrol-"))
  snapshot = directory / "before.tsv"
  snapshot.write_text("\n".join(before) + "\n")
  print(f"Private PowerDNS snapshot: {snapshot}", flush=True)
  ir = directory / "cleanup.json"
  ir.write_text(json.dumps(plan))
  options = ["--no-populate", "--domains", ZONE, "--ir", ir]
  subprocess.run(["dnscontrol", "preview", *options], cwd=HERE, check=True)
  if input(f"Type {ZONE} to remove all cluster records and publish static DNS: ") != ZONE:
    return
  if inventory() != before:
    raise SystemExit("Zone changed after preview; start again")
  subprocess.run(["dnscontrol", "push", *options], cwd=HERE, check=True)


if __name__ == "__main__":
  main()
