"""Device types from YAML in the community devicetype-library format.

config/netbox/device-types/library/ holds unchanged copies from the community
library. custom/ holds corrected copies and models the library doesn't have.
Patch panels use the NetBox 4.5+ `port-mappings` list
(front_port, front_port_position, rear_port, rear_port_position).

Only missing objects are created: an existing device type or component
template is left as it is, so edits made in NetBox stick.
"""

from __future__ import annotations

from pathlib import Path

import yaml

from barn.netbox.api import Writer, info, slugify

TYPE_FIELDS = ("part_number", "u_height", "is_full_depth", "airflow", "weight", "weight_unit", "comments")
COMPONENT_FIELDS = (
    "label", "type", "description", "mgmt_only", "poe_mode", "poe_type",
    "positions", "color", "maximum_draw", "allocated_draw",
    "position",  # module bays only
)

# YAML key -> NetBox endpoint name, in creation order (rear before front, so
# front ports can map onto them).
COMPONENTS = (
    ("interfaces", "interface_templates"),
    ("console-ports", "console_port_templates"),
    ("power-ports", "power_port_templates"),
    ("power-outlets", "power_outlet_templates"),
    ("module-bays", "module_bay_templates"),
    ("rear-ports", "rear_port_templates"),
    ("front-ports", "front_port_templates"),
)


def files(root: Path) -> list[Path]:
    return sorted(p for p in root.rglob("*.y*ml") if p.is_file())


def load_all(w: Writer, root: Path) -> None:
    info(f"Device types from {root}")
    for path in files(root):
        load_one(w, yaml.safe_load(path.read_text()))


def load_one(w: Writer, doc: dict) -> None:
    dcim = w.nb.dcim
    mfr = w.ensure(dcim.manufacturers, {"slug": slugify(doc["manufacturer"])},
                   {"name": doc["manufacturer"]}, label=f"manufacturer {doc['manufacturer']}")
    slug = doc.get("slug") or slugify(f"{doc['manufacturer']} {doc['model']}")
    dt = dcim.device_types.get(slug=slug)
    if dt is None:
        data = {"manufacturer": mfr.id, "model": doc["model"], "slug": slug}
        data.update({k: doc[k] for k in TYPE_FIELDS if k in doc})
        dt = dcim.device_types.create(data)
        w.created += 1
        info(f"  + device type {doc['model']}")

    # Port mappings from the YAML, by front port name.
    mappings: dict[str, list[dict]] = {}
    for m in doc.get("port-mappings", []):
        mappings.setdefault(str(m["front_port"]), []).append(m)

    for key, endpoint_name in COMPONENTS:
        if not doc.get(key):
            continue
        endpoint = getattr(dcim, endpoint_name)
        existing = {t.name for t in endpoint.filter(device_type_id=dt.id)}
        if key == "front-ports":
            rear = {t.name: t.id for t in dcim.rear_port_templates.filter(device_type_id=dt.id)}
        for comp in doc.get(key, []):
            name = str(comp["name"])
            if name in existing:
                continue
            data = {"device_type": dt.id, "name": name}
            data.update({k: comp[k] for k in COMPONENT_FIELDS if k in comp})
            if key == "front-ports":
                maps = mappings.get(name, [])
                if not maps and "rear_port" in comp:  # pre-4.5 format
                    maps = [{"front_port_position": 1, "rear_port": comp["rear_port"],
                             "rear_port_position": comp.get("rear_port_position", 1)}]
                data["rear_ports"] = [
                    {"position": m.get("front_port_position", 1),
                     "rear_port": rear[str(m["rear_port"])],
                     "rear_port_position": m.get("rear_port_position", 1)}
                    for m in maps
                ]
            endpoint.create(data)
            w.created += 1
        added = len(doc.get(key, [])) - len(existing & {str(c["name"]) for c in doc.get(key, [])})
        if added:
            info(f"    {doc['model']}: {added} {key}")
