import unittest

from cleanup import ZONE, cleanup_plan


def row(name, kind, value):
  return f"{name}.{ZONE}\t{name}\t300\tIN\t{kind}\t{value}"


def marker(label):
  return row(f"k8s-int.{label}", "TXT", "heritage=external-dns,external-dns/owner=home-ops")


def removals(*rows):
  zone = {
    "name": ZONE,
    "external_dns_prefix": "k8s-int.",
    "ignore_external_dns": True,
    "records": [],
  }
  plan = cleanup_plan({"domains": [zone]}, rows)
  return {(r["name"], r["type"]) for r in plan["domains"][0]["recordsabsent"]}


class CleanupOwnershipTest(unittest.TestCase):
  def test_dotted_legacy_hostname_does_not_claim_parent(self):
    self.assertEqual(
      removals(marker("a.foo"), row("foo", "A", "192.0.2.1"), row("a.foo", "A", "192.0.2.2")),
      {("k8s-int.a.foo", "TXT"), ("a.foo", "A")},
    )

  def test_literal_hostname_with_type_prefix(self):
    self.assertEqual(
      removals(
        row("cname-api", "A", "192.0.2.1"),
        row("cname-api", "AAAA", "2001:db8::1"),
        row("api", "A", "192.0.2.2"),
        marker("cname-api"),
      ),
      {("k8s-int.cname-api", "TXT"), ("cname-api", "A"), ("cname-api", "AAAA")},
    )

  def test_typed_ownership_is_rrset_specific_regardless_of_order(self):
    rows = [marker("a-api"), row("api", "A", "192.0.2.1"), row("api", "AAAA", "2001:db8::1")]
    for order in (rows, reversed(rows)):
      self.assertEqual(removals(*order), {("k8s-int.a-api", "TXT"), ("api", "A")})

  def test_ambiguous_marker_stops_cleanup(self):
    with self.assertRaisesRegex(SystemExit, "Ambiguous ownership"):
      removals(
        marker("cname-api"), row("api", "CNAME", "app.example."), row("cname-api", "A", "192.0.2.1")
      )

  def test_marker_cannot_select_zone_apex(self):
    for label in ("@", "a-@"):
      with self.assertRaisesRegex(SystemExit, "apex ownership"):
        removals(marker(label))
