"""barn-netbox load: seed NetBox from a reviewed inventory.

The default workbook predates the hardware import. Running spreadsheet steps
can overwrite assignments or recreate retired devices. For catalog additions,
run only `barn-netbox load device-types`. See config/netbox/README.md.

Sources, in order:
  1. config/netbox/device-types/**.yaml: manufacturers, device types, port templates.
  2. cabling.xlsx (the planning spreadsheet): Locations, Roles, Devices,
     Cables, and the switch port each Port Plan row lands on.
  3. terraform/modules/globals/inventory.json: IP addresses, DNS names, MACs,
     Proxmox VMs, and the UniFi port profile on each switch port.

It runs in steps (`barn-netbox load --help` lists them); name one or more to
run only those, e.g. `barn-netbox load cables port-profiles`. A step reads
what earlier steps made from NetBox, so it can run alone once they have run.
Objects are matched by name (cables by their ends), so a rerun only adds
what's missing and corrects fields that differ from the sources. After the
first load NetBox is the source of truth: change it there and run
`barn-netbox export`.
"""

from __future__ import annotations

import ipaddress
from dataclasses import dataclass
from pathlib import Path

import openpyxl

from barn.netbox import devicetypes
from barn.netbox.api import HOME_DOMAIN, Writer, info, slugify
from barn.netbox.inventory import Inventory

SITE = "Home"
RACK = "rack-01"
CLUSTER_TYPE = "Proxmox VE"
CLUSTER = "pve"
PROFILE_FIELD = "unifi_port_profile"
PROFILE_CHOICE_SET = "UniFi port profiles"

# The port profiles stacks/unifi defines (locals trunks and access). The unifi
# stack checks exported profiles against its own list. Keep the NetBox
# choice set in sync when adding a profile.
PORT_PROFILES = [
    "Trunk: gateway", "Trunk: proxmox", "Trunk: AP", "Trunk: switch",
    "Access: management", "Disabled",
    "Access: trusted", "Access: servers", "Access: iot", "Access: local", "Access: cameras",
]

# Roles the spreadsheet doesn't have, for devices only inventory.json knows.
EXTRA_ROLES = {"Media player": "00897b", "Virtual machine": "00bcd4"}

# Which interface a host's address sits on, where it isn't the device's only
# port. AMT shares the host's NIC (and MAC).
IP_INTERFACE = {
    "opnsense": ("opnsense", "igc0"),
    "pve-01": ("pve-01", "ethernet-2/1"),
    "pve-01-amt": ("pve-01", "ethernet-2/1"),
    "pve-02": ("pve-02", "LAN"),
    "pve-02-amt": ("pve-02", "LAN"),
    "synology": ("synology", "LAN 1"),
    "printer": ("printer", "eth0"),  # its Wi-Fi is off
    # These reservations are for the Wi-Fi MAC.
    "joe-mac": ("joe-mac", "wireless"),
    "appletv": ("appletv", "wireless"),
    "basement-workshop-camera": ("basement-workshop-camera", "wlan0"),
    "screened-porch-camera": ("screened-porch-camera", "wlan0"),
    "basement-utility-camera": ("basement-utility-camera", "wlan0"),
    "water-main-camera": ("water-main-camera", "wlan0"),
    "switch-01": ("switch-01", "mgmt"),
    "switch-02": ("switch-02", "mgmt"),
}
# Interfaces to add to a device that its type doesn't have.
EXTRA_INTERFACES = {
    ("switch-01", "mgmt"): "virtual",
    ("switch-02", "mgmt"): "virtual",
}

# Wi-Fi devices the spreadsheet doesn't have: role and device type slug.
# Never infer a hardware model from a hostname suffix.
RESERVATION_CLIENTS = {
    "joe-mac": ("Workstation", "apple-macbook-pro-14-inch-2023"),
    "appletv": ("Media player", "apple-appletv141"),
    "basement-workshop-camera": ("Camera", "reolink-e1-pro"),
    "screened-porch-camera": ("Camera", "reolink-e1-pro"),
    "basement-utility-camera": ("Camera", "reolink-e1-pro"),
    "water-main-camera": ("Camera", "reolink-e1-pro"),
}


def _rows(ws) -> list[dict]:
    it = ws.iter_rows(values_only=True)
    header = [str(h).strip() if h is not None else "" for h in next(it)]
    out = []
    for r in it:
        if all(v is None for v in r):
            continue
        out.append({h: v for h, v in zip(header, r) if h})
    return out


def _s(v) -> str:
    return "" if v is None else str(v).strip()


@dataclass
class Cabling:
    locations: list[dict]
    roles: list[dict]
    devices: list[dict]
    cables: list[dict]
    port_plan: list[dict]
    port_names: dict[tuple[str, int], str]  # (switch, port #) -> NetBox interface

    @classmethod
    def read(cls, path: Path) -> Cabling:
        wb = openpyxl.load_workbook(path, data_only=True, read_only=True)
        caps = _rows(wb["Port Caps"])
        return cls(
            locations=_rows(wb["Locations"]),
            roles=_rows(wb["Roles"]),
            devices=_rows(wb["Devices"]),
            cables=_rows(wb["Cables"]),
            port_plan=_rows(wb["Port Plan"]),
            port_names={(_s(r["switch"]), int(r["port #"])): _s(r["NetBox interface"])
                        for r in caps if r.get("switch") and r.get("port #")},
        )


class Loader:
    def __init__(self, w: Writer, cabling: Cabling | None, inv: Inventory):
        self.w, self.nb, self.c, self.inv = w, w.nb, cabling, inv
        self.dcim = w.nb.dcim

    # ---------------------------------------------------------- organisation

    def organisation(self) -> None:
        info("Site, locations, roles, rack")
        d = self.dcim
        self.site = self.w.ensure(d.sites, {"slug": slugify(SITE)}, {"name": SITE, "status": "active"},
                                  label=f"site {SITE}")
        self.locations = {}
        for r in self.c.locations:
            loc = self.w.ensure(d.locations, {"site_id": self.site.id, "slug": _s(r["slug"])},
                                {"name": _s(r["name"]), "site": self.site.id, "status": _s(r.get("status")) or "active"},
                                label=f"location {r['name']}")
            self.locations[loc.name] = loc
        self.roles = {}
        roles = [(_s(r["name"]), _s(r["slug"]), _s(r["color"])) for r in self.c.roles]
        roles += [(n, slugify(n), c) for n, c in EXTRA_ROLES.items()]
        for name, slug, color in roles:
            self.roles[name] = self.w.ensure(d.device_roles, {"slug": slug}, {"name": name, "color": color.lower()},
                                             label=f"role {name}")
        self.rack = self.w.ensure(d.racks, {"site_id": self.site.id, "name": RACK},
                                  {"site": self.site.id, "location": self.locations["Basement"].id, "status": "active"},
                                  label=f"rack {RACK}")

    # ---------------------------------------------------------------- devices

    def _device_type(self, manufacturer: str, model: str):
        dt = self.dcim.device_types.get(model=model, manufacturer=slugify(manufacturer))
        if dt is None:
            raise SystemExit(f"error: no device type '{manufacturer} {model}'; add its YAML under config/netbox/device-types/")
        return dt

    def devices(self) -> None:
        info("Devices")
        self.device = {}
        for r in self.c.devices:
            name = _s(r["name"])
            loc = self.locations.get(_s(r.get("location")))
            data = {
                "role": self.roles[_s(r["role"])].id,
                "device_type": self._device_type(_s(r["manufacturer"]), _s(r["device_type"])).id,
                "site": self.site.id,
                "location": loc.id if loc else None,
                "rack": self.rack.id if _s(r.get("rack")) == RACK else None,
                "status": _s(r.get("status")) or "active",
            }
            self.device[name] = self.w.ensure(self.dcim.devices, {"name": name}, data, label=f"device {name}")

        # Preserve any more specific device types assigned in NetBox since seeding.
        for name, (role, slug) in RESERVATION_CLIENTS.items():
            if name in self.device or name in self.inv.vms or not self.inv.hosts.get(name, {}).get("mac"):
                continue
            existing = self.dcim.devices.get(name=name)
            if existing:
                self.device[name] = existing
                continue
            wifi = self.dcim.device_types.get(slug=slug)
            if wifi is None:
                raise SystemExit(f"error: missing type {slug} for {name}; run barn-netbox load device-types")
            self.device[name] = self.w.ensure(
                self.dcim.devices, {"name": name},
                {"role": self.roles[role].id, "device_type": wifi.id, "site": self.site.id, "status": "active"},
                label=f"device {name} (Wi-Fi)")

        for (dev, iface), type_ in EXTRA_INTERFACES.items():
            if dev in self.device:
                self.w.ensure(self.dcim.interfaces, {"device_id": self.device[dev].id, "name": iface},
                              {"device": self.device[dev].id, "type": type_}, label=f"interface {dev} {iface}")

    def _iface(self, device: str, name: str):
        rec = self.dcim.interfaces.get(device=device, name=name)
        if rec is None:
            raise SystemExit(f"error: {device} has no interface '{name}'")
        return rec

    # ---------------------------------------------------------------- cables

    def _term(self, device: str, kind: str, name: str) -> dict:
        ep = {"dcim.interface": self.dcim.interfaces, "dcim.frontport": self.dcim.front_ports,
              "dcim.rearport": self.dcim.rear_ports}[kind]
        rec = ep.get(device=device, name=name)
        if rec is None:
            raise SystemExit(f"error: cable end {device} {kind} '{name}' doesn't exist")
        return {"object_type": kind, "object_id": rec.id, "_rec": rec}

    def _cable(self, a: dict, b: dict, data: dict, label: str) -> None:
        if a["_rec"].cable or b["_rec"].cable:
            if a["_rec"].cable and b["_rec"].cable and a["_rec"].cable.id == b["_rec"].cable.id:
                return  # already there
            info(f"  ! {label}: an end is already cabled elsewhere; left as is")
            return
        strip = lambda t: {k: v for k, v in t.items() if not k.startswith("_")}
        self.dcim.cables.create({"a_terminations": [strip(a)], "b_terminations": [strip(b)], **data})
        self.w.created += 1
        info(f"  + cable {label}")

    def cables(self) -> None:
        info("Cables")
        for r in self.c.cables:
            a = self._term(_s(r["side_a_device"]), _s(r["side_a_type"]), _s(r["side_a_name"]))
            b = self._term(_s(r["side_b_device"]), _s(r["side_b_type"]), _s(r["side_b_name"]))
            data = {"type": _s(r.get("type")) or "cat6", "status": "connected",
                    "description": _s(r.get("description"))}
            if r.get("label"):
                data["label"] = _s(r["label"])
            self._cable(a, b, data, f"{r['side_a_device']} {r['side_a_name']} - {r['side_b_device']} {r['side_b_name']}")

        # Port Plan rows that land on a switch port and have no cable yet: a
        # direct cable. Panels in between aren't recorded yet.
        for r in self.c.port_plan:
            if _s(r.get("connect?")) != "switch" or not r.get("switch port #"):
                continue
            dev, iface, sw = _s(r["device (NetBox)"]), _s(r["interface"]), _s(r["switch"])
            port = self.c.port_names.get((sw, int(r["switch port #"])))
            if not port:
                raise SystemExit(f"error: Port Plan: {sw} has no port {r['switch port #']}")
            a = self._term(dev, "dcim.interface", iface)
            b = self._term(sw, "dcim.interface", port)
            path = _s(r.get("path (panels between)"))
            desc = "patch cord in rack" if path.startswith("direct") else "path through patch panels not recorded yet"
            media = "dac-passive" if "DAC" in path or _s(r.get("connector")) == "SFP+" else "cat6"
            self._cable(a, b, {"type": media, "status": "connected", "description": desc},
                        f"{dev} {iface} - {sw} {port}")

    # ------------------------------------------------------- switch profiles

    def port_profiles(self) -> None:
        info("UniFi port profiles")
        ext = self.nb.extras
        cs = self.w.ensure(ext.custom_field_choice_sets, {"name": PROFILE_CHOICE_SET},
                           {"extra_choices": [[p, p] for p in PORT_PROFILES],
                            "description": "Port profiles barn's unifi stack defines"},
                           label=f"choice set {PROFILE_CHOICE_SET}")
        self.w.ensure(ext.custom_fields, {"name": PROFILE_FIELD},
                      {"object_types": ["dcim.interface"], "type": "select", "choice_set": cs.id,
                       "label": "UniFi port profile", "group_name": "UniFi",
                       "description": "Profile stacks/unifi assigns to this switch port. Empty keeps the switch default."},
                      label=f"custom field {PROFILE_FIELD}")
        for sw, ports in self.inv.switch_ports.items():
            for n, p in ports.items():
                port = self.c.port_names.get((sw, int(n)))
                rec = self._iface(sw, port)
                data = {"custom_fields": {PROFILE_FIELD: p["profile"]}}
                if not rec.cable:  # no cable to name the port after
                    data["description"] = p["name"]
                self.w.ensure(self.dcim.interfaces, {"id": rec.id}, data, label=f"{sw} {port} = {p['profile']}")

    # ------------------------------------------------------------------- VMs

    def vms(self) -> None:
        info("Virtual machines")
        v = self.nb.virtualization
        ct = self.w.ensure(v.cluster_types, {"slug": slugify(CLUSTER_TYPE)}, {"name": CLUSTER_TYPE},
                           label=f"cluster type {CLUSTER_TYPE}")
        self.cluster = self.w.ensure(v.clusters, {"name": CLUSTER},
                                     {"type": ct.id, "status": "active", "scope_type": "dcim.site",
                                      "scope_id": self.site.id}, label=f"cluster {CLUSTER}")
        for node in sorted({vm["node"] for vm in self.inv.vms.values()}):
            self.w.ensure(self.dcim.devices, {"name": node}, {"cluster": self.cluster.id}, label=f"{node} in {CLUSTER}")
        self.vm = {}
        for name, vm in self.inv.vms.items():
            rec = self.w.ensure(v.virtual_machines, {"name": name}, {
                "cluster": self.cluster.id, "site": self.site.id,
                "device": self.device[vm["node"]].id, "role": self.roles["Virtual machine"].id,
                "status": "active", "vcpus": vm["vcpus"], "memory": vm["memory_mb"],
                "description": vm.get("description", ""),
            }, label=f"vm {name}")
            self.w.ensure(v.virtual_disks, {"virtual_machine_id": rec.id, "name": "scsi0"},
                          {"virtual_machine": rec.id, "size": vm["disk_gb"] * 1000}, label=f"vm {name} disk")
            self.w.ensure(v.interfaces, {"virtual_machine_id": rec.id, "name": "eth0"},
                          {"virtual_machine": rec.id}, label=f"vm {name} eth0")
            self.vm[name] = rec

    # ------------------------------------------------------------ addresses

    def _assigned_iface(self, name: str):
        """(object_type, interface record, owner kind, owner record) or None."""
        if name in self.vm:
            rec = self.nb.virtualization.interfaces.get(virtual_machine_id=self.vm[name].id, name="eth0")
            return "virtualization.vminterface", rec, "vm", self.vm[name]
        dev, iface = IP_INTERFACE.get(name, (name, None))
        if dev not in self.device:
            return None
        if iface is None:
            ifaces = list(self.dcim.interfaces.filter(device_id=self.device[dev].id))
            if len(ifaces) != 1:
                cands = [i for i in ifaces if i.name in ("eth0", "wlan0", "Port 1")]
                if len(cands) != 1:
                    return None
                ifaces = cands
            rec = ifaces[0]
        else:
            rec = self._iface(dev, iface)
        return "dcim.interface", rec, "device" if dev == name else None, self.device[dev]

    def addresses(self) -> None:
        info("IP addresses and MACs")
        ipam = self.nb.ipam
        for name, h in self.inv.hosts.items():
            net = ipaddress.ip_interface(f"{h['ip']}/24")
            target = self._assigned_iface(name)
            data = {"dns_name": f"{name}.{HOME_DOMAIN}", "description": h.get("description", ""),
                    "status": "active" if target else "reserved"}
            if target:
                otype, iface, _, _ = target
                data.update(assigned_object_type=otype, assigned_object_id=iface.id)
            ip = self.w.ensure(ipam.ip_addresses, {"address": str(net)}, data, label=f"ip {name} {net}")

            if not target:
                continue
            otype, iface, owner_kind, owner = target
            if owner_kind:  # the device's/VM's own address
                ep = self.nb.virtualization.virtual_machines if owner_kind == "vm" else self.dcim.devices
                self.w.ensure(ep, {"id": owner.id}, {"primary_ip4": ip.id}, label=f"{owner.name} primary IP")
            if h.get("mac"):
                mac = h["mac"].upper()
                m = self.w.ensure(self.dcim.mac_addresses, {"mac_address": mac},
                                  {"assigned_object_type": otype, "assigned_object_id": iface.id},
                                  label=f"mac {name} {mac}")
                ep = self.nb.virtualization.interfaces if otype.startswith("virtualization") else self.dcim.interfaces
                self.w.ensure(ep, {"id": iface.id}, {"primary_mac_address": m.id}, label=f"{name} primary MAC")

    # ------------------------------------------------------------------ steps

    def read_state(self) -> None:
        """What later steps look up (site, roles, devices, VMs...), read from
        NetBox, so any step can run on its own once its prerequisites exist."""
        d, v = self.dcim, self.nb.virtualization
        self.site = d.sites.get(slug=slugify(SITE))
        site_id = self.site.id if self.site else None
        self.locations = {loc.name: loc for loc in d.locations.filter(site_id=site_id)} if site_id else {}
        self.roles = {r.name: r for r in d.device_roles.all()}
        self.rack = d.racks.get(site_id=site_id, name=RACK) if site_id else None
        self.device = {dev.name: dev for dev in d.devices.all()}
        self.cluster = v.clusters.get(name=CLUSTER)
        self.vm = {vm.name: vm for vm in v.virtual_machines.filter(cluster=CLUSTER)} if self.cluster else {}

    def require(self, what: str, ok: bool, step: str) -> None:
        if not ok:
            raise SystemExit(f"error: NetBox has no {what} yet; run `barn-netbox load {step}` first")

    def run(self, steps: list[str], device_type_root: Path) -> None:
        for step in steps:
            if step == "device-types":
                devicetypes.load_all(self.w, device_type_root)
                continue
            self.read_state()
            if step != "sites":
                self.require(f"site '{SITE}'", self.site is not None, "sites")
            if step in ("cables", "port-profiles", "vms", "addresses"):
                self.require("devices", bool(self.device), "devices")
            if step == "addresses":
                self.require(f"cluster '{CLUSTER}'", self.cluster is not None, "vms")
            STEPS[step][0](self)


# name -> (method, needs cabling.xlsx, help), in the order `load` runs them.
STEPS = {
    "device-types": (None, False, "manufacturers, device types and port templates from config/netbox/device-types/"),
    "sites": (Loader.organisation, True, "site Home, locations, roles and rack-01 (spreadsheet)"),
    "devices": (Loader.devices, True, "devices from the Devices sheet, plus the known Wi-Fi devices"),
    "cables": (Loader.cables, True, "the Cables sheet, then a direct cable per Port Plan row on a switch port"),
    "port-profiles": (Loader.port_profiles, True, "the UniFi port profile field and each switch port's value"),
    "vms": (Loader.vms, False, "cluster pve and the VMs in inventory.json"),
    "addresses": (Loader.addresses, False, "IP addresses, DNS names, MACs and primary IPs from inventory.json"),
}
