"""barn-netbox export: NetBox -> terraform/modules/globals/inventory.json.

  hosts         every IP address whose DNS name ends in .$BARN_HOME_DOMAIN,
                keyed by the name's first label; mac is the primary MAC of the
                interface the address is assigned to ("" if none)
  vms           virtual machines in the "pve" cluster: node (the device they
                run on), vcpus, memory (MB), disk (GB = NetBox MB / 1000)
  switch_ports  interfaces of devices with the Switch role that have a UniFi
                port profile, keyed by port number, named after the device at
                the far end of the cable path (patch panels are traced
                through), or the interface description when there's no cable
"""

from __future__ import annotations

import ipaddress
import re

import pynetbox

from barn.netbox.api import HOME_DOMAIN, info
from barn.netbox.inventory import Inventory
from barn.netbox.load import CLUSTER, PROFILE_FIELD


class ExportError(Exception):
    pass


def _port_number(iface) -> int:
    """UniFi port index: the interface label if it's a number, else the number
    at the end of its name ('Port 7' -> 7, 'SFP+ 25' -> 25)."""
    label = (iface.label or "").strip()
    if label.isdigit():
        return int(label)
    m = re.search(r"(\d+)$", iface.name)
    if not m:
        raise ExportError(f"{iface.device.name} {iface.name}: can't tell its port number; set its label to it")
    return int(m.group(1))


def _far_end_name(iface) -> str:
    ends = iface.connected_endpoints or []
    names = sorted({e.device.name for e in ends if getattr(e, "device", None)})
    if names:
        return ", ".join(names)
    peers = iface.link_peers or []
    names = sorted({p.device.name for p in peers if getattr(p, "device", None)})
    if names:
        return ", ".join(names)
    if iface.description:
        return iface.description
    raise ExportError(
        f"{iface.device.name} {iface.name} has a port profile but no cable or description to name it by"
    )


def build(nb: pynetbox.api) -> Inventory:
    inv = Inventory()
    suffix = "." + HOME_DOMAIN

    def primary_mac(otype: str | None, oid: int | None) -> str:
        if not oid:
            return ""
        ep = nb.virtualization.interfaces if otype == "virtualization.vminterface" else nb.dcim.interfaces
        iface = ep.get(oid)
        pm = iface.primary_mac_address if iface else None
        return pm.mac_address.lower() if pm else ""

    for ip in nb.ipam.ip_addresses.filter(dns_name__iew=suffix):
        dns = (ip.dns_name or "").lower()
        if not dns.endswith(suffix):
            continue
        name = dns[: -len(suffix)].split(".")[0]
        if name in inv.hosts:
            raise ExportError(f"two IP addresses are named {name}{suffix}")
        mac = primary_mac(ip.assigned_object_type, ip.assigned_object_id)
        inv.hosts[name] = {
            "ip": str(ipaddress.ip_interface(ip.address).ip),
            "mac": mac,
            "description": ip.description or "",
        }

    for vm in nb.virtualization.virtual_machines.filter(cluster=CLUSTER):
        if not vm.device:
            raise ExportError(f"vm {vm.name} has no device (Proxmox node) set")
        inv.vms[vm.name] = {
            "node": vm.device.name,
            "vcpus": int(vm.vcpus or 0),
            "memory_mb": int(vm.memory or 0),
            "disk_gb": int(vm.disk or 0) // 1000,
            "description": vm.description or "",
        }

    for sw in nb.dcim.devices.filter(role="switch"):
        ports = {}
        for iface in nb.dcim.interfaces.filter(device_id=sw.id):
            profile = (iface.custom_fields or {}).get(PROFILE_FIELD)
            if isinstance(profile, dict):  # NetBox 4.7+ returns {value, label}
                profile = profile.get("value")
            if not profile:
                continue
            n = str(_port_number(iface))
            if n in ports:
                raise ExportError(f"{sw.name}: two interfaces are port {n}")
            ports[n] = {"name": _far_end_name(iface), "profile": profile}
        if ports:
            inv.switch_ports[sw.name] = ports

    info(f"{len(inv.hosts)} hosts, {len(inv.vms)} VMs, "
         f"{sum(len(p) for p in inv.switch_ports.values())} switch ports with a profile")
    return inv
