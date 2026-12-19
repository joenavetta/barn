"""Connect to NetBox, and small idempotent helpers on top of pynetbox."""

from __future__ import annotations

import asyncio
import os
import re
import sys
from pathlib import Path
from typing import Any

import pynetbox
from pynetbox.core.response import Record

# Defaults in config/barn.env; the shell wins.
URL = os.environ.get("BARN_NETBOX_URL") or "http://netbox.home.cowshed.cc"
# API Credential item with the v2 token (nbt_<key>.<secret>) in `credential`.
TOKEN_ITEM = os.environ.get("BARN_NETBOX_TOKEN_ITEM") or "netbox.api.barn"
HOME_DOMAIN = os.environ.get("BARN_HOME_DOMAIN") or "home.cowshed.cc"


def barn_root() -> Path:
    root = os.environ.get("BARN_ROOT")
    if root:
        return Path(root)
    # src/barn/netbox/api.py -> repo root
    return Path(__file__).resolve().parents[5]


def info(msg: str) -> None:
    print(msg, file=sys.stderr)


async def _token_from_1password() -> str:
    from barn.op import vault

    client = await vault.connect()
    vid = await vault.vault_id(client)
    matches = [i for i in await vault.list_items(client, vid) if i.title == TOKEN_ITEM]
    if len(matches) != 1:
        raise SystemExit(
            f"error: expected one 1Password item '{TOKEN_ITEM}', found {len(matches)}. "
            "Create the NetBox API token first (config/netbox/README.md), or set NETBOX_TOKEN."
        )
    item = await client.items.get(vid, matches[0].id)
    for f in item.fields:
        if f.id == "credential" or f.title.lower() == "credential":
            return f.value
    raise SystemExit(f"error: '{TOKEN_ITEM}' has no 'credential' field")


def clean_token(raw: str) -> str:
    """The token as pynetbox wants it: nbt_<key>.<secret> (v2) or the bare v1
    secret. Drops whitespace and a pasted "Bearer "/"Token " prefix."""
    token = " ".join(raw.split())
    for prefix in ("Bearer ", "Token "):
        if token.lower().startswith(prefix.lower()):
            token = token[len(prefix):]
    if " " in token:
        raise SystemExit("error: the NetBox token has spaces in it; store only nbt_<key>.<secret>")
    if not token.startswith("nbt_") and "." in token:
        token = "nbt_" + token  # key.secret without the prefix
    return token


def connect() -> pynetbox.api:
    token = clean_token(os.environ.get("NETBOX_TOKEN") or asyncio.run(_token_from_1password()))
    nb = pynetbox.api(URL, token=token)
    try:
        version = nb.version
    except Exception as e:
        raise SystemExit(f"error: can't reach NetBox at {URL}: {e}") from e
    info(f"NetBox {version} at {URL}")
    return nb


def slugify(text: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", text.lower().replace("+", "-plus")).strip("-")
    return s


def _plain(value: Any) -> Any:
    """What a Record attribute is, in the form the API accepts on write."""
    if isinstance(value, Record):
        d = dict(value)
        if "id" in d:
            return d["id"]
        if "value" in d:  # choice field, e.g. status
            return d["value"]
        return d
    if isinstance(value, dict) and "value" in value:
        return value["value"]
    if isinstance(value, list):
        return [_plain(v) for v in value]
    return value


class Writer:
    """get-or-create plus update-if-different, printing every change."""

    def __init__(self, nb: pynetbox.api):
        self.nb = nb
        self.created = 0
        self.updated = 0

    def ensure(self, endpoint, lookup: dict, data: dict | None = None, label: str = "") -> Record:
        data = data or {}
        rec = endpoint.get(**lookup)
        what = label or f"{endpoint.name} {lookup}"
        if rec is None:
            rec = endpoint.create({**lookup, **data})
            self.created += 1
            info(f"  + {what}")
            return rec
        changes = {}
        for k, v in data.items():
            current = _plain(getattr(rec, k, None))
            if k == "custom_fields":
                cf = {ck: cv for ck, cv in v.items() if _plain((current or {}).get(ck)) != cv}
                if cf:
                    changes[k] = cf
            elif current != v and not (current in (None, "") and v in (None, "")):
                changes[k] = v
        if changes:
            rec.update(changes)
            self.updated += 1
            info(f"  ~ {what}: {', '.join(sorted(changes))}")
            rec = endpoint.get(rec.id)
        return rec
