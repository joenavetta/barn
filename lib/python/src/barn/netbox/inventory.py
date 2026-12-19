"""terraform/modules/globals/inventory.json: what the Terraform stacks read.

`barn-netbox export` writes it from NetBox, and `barn-netbox load` reads it to
seed NetBox the first time. The globals module turns it into the hosts, macs,
vms and switch_ports outputs. Layout:

    {
      "hosts":        {"<name>": {"ip": "10.42.1.5", "mac": "", "description": ""}},
      "vms":          {"<name>": {"node": "pve-01", "vcpus": 2, "memory_mb": 4096,
                                  "disk_gb": 50, "description": ""}},
      "switch_ports": {"<switch>": {"<port #>": {"name": "pve-01",
                                                 "profile": "Trunk: proxmox"}}}
    }

The output is sorted (hosts by address, ports by number) so a re-export of the
same NetBox data gives the same bytes and git diffs show only real changes.
"""

from __future__ import annotations

import ipaddress
import json
from dataclasses import dataclass, field
from pathlib import Path

COMMENT = (
    "Written by `barn-netbox export` from NetBox, the source of truth. "
    "Change NetBox, then export; don't edit this file by hand."
)


@dataclass
class Inventory:
    hosts: dict[str, dict] = field(default_factory=dict)
    vms: dict[str, dict] = field(default_factory=dict)
    switch_ports: dict[str, dict[str, dict]] = field(default_factory=dict)

    @classmethod
    def read(cls, path: Path) -> Inventory:
        data = json.loads(path.read_text())
        return cls(
            hosts=data.get("hosts", {}),
            vms=data.get("vms", {}),
            switch_ports=data.get("switch_ports", {}),
        )

    def dumps(self) -> str:
        hosts = {
            name: {"ip": h["ip"], "mac": h.get("mac", ""), "description": h.get("description", "")}
            for name, h in sorted(
                self.hosts.items(), key=lambda kv: (ipaddress.ip_address(kv[1]["ip"]), kv[0])
            )
        }
        vms = {
            name: {
                "node": v["node"],
                "vcpus": v["vcpus"],
                "memory_mb": v["memory_mb"],
                "disk_gb": v["disk_gb"],
                "description": v.get("description", ""),
            }
            for name, v in sorted(self.vms.items())
        }
        ports = {
            switch: {
                str(n): {"name": p["name"], "profile": p["profile"]}
                for n, p in sorted(by_port.items(), key=lambda kv: int(kv[0]))
            }
            for switch, by_port in sorted(self.switch_ports.items())
        }
        # One line per host, VM and port, so a change is a one-line diff.
        def leaf(d: dict) -> str:
            return json.dumps(d, ensure_ascii=False)

        def block(items: dict, indent: str) -> str:
            if not items:
                return "{}"
            lines = [f"{indent}  {json.dumps(k)}: {leaf(v)}" for k, v in items.items()]
            return "{\n" + ",\n".join(lines) + f"\n{indent}}}"

        switches = ",\n".join(
            f"    {json.dumps(s)}: {block(p, '    ')}" for s, p in ports.items()
        )
        return (
            "{\n"
            f'  "_comment": {json.dumps(COMMENT)},\n'
            f'  "hosts": {block(hosts, "  ")},\n'
            f'  "vms": {block(vms, "  ")},\n'
            f'  "switch_ports": {{\n{switches}\n  }}\n'
            "}\n"
        )

    def write(self, path: Path) -> None:
        path.write_text(self.dumps())
