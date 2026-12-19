"""barn-netbox: NetBox is the source of truth for machines, VMs and switch ports.

    barn-netbox load [STEP ...] [--cabling FILE]
                                        seed NetBox, all steps or the ones named
    barn-netbox export [--check]        write terraform/modules/globals/inventory.json

The Terraform stacks read inventory.json through the globals module, so they
never need NetBox to be up. After changing NetBox, run `barn-netbox export`,
review `git diff`, and commit it with the stack changes it causes.

NetBox URL: BARN_NETBOX_URL. Token: NETBOX_TOKEN, or else the 1Password API
Credential named by BARN_NETBOX_TOKEN_ITEM (netbox.api.barn).
"""

from __future__ import annotations

import argparse
import difflib
import sys
from pathlib import Path

from barn.netbox import api
from barn.netbox.export import ExportError, build
from barn.netbox.inventory import Inventory
from barn.netbox.load import STEPS, Cabling, Loader

RAW = argparse.RawDescriptionHelpFormatter
DEFAULT_CABLING = Path.home() / "Projects/NetworkUpgrade/netbox/cabling.xlsx"


def inventory_path() -> Path:
    return api.barn_root() / "terraform/modules/globals/inventory.json"


def cmd_load(args: argparse.Namespace) -> int:
    unknown = [s for s in args.steps if s not in STEPS]
    if unknown:
        raise SystemExit(f"error: unknown step {', '.join(unknown)}; choose from {', '.join(STEPS)}")
    steps = [name for name in STEPS if name in args.steps] if args.steps else list(STEPS)
    cabling = None
    if any(STEPS[name][1] for name in steps):
        path = Path(args.cabling).expanduser()
        if not path.is_file():
            raise SystemExit(f"error: {path} not found (pass --cabling)")
        cabling = Cabling.read(path)
    nb = api.connect()
    w = api.Writer(nb)
    api.info(f"Steps: {', '.join(steps)}")
    Loader(w, cabling, Inventory.read(inventory_path())).run(steps, api.barn_root() / "config/netbox/device-types")
    api.info(f"Done: {w.created} created, {w.updated} updated.")
    if steps == list(STEPS):
        api.info("Next: `barn-netbox export` should leave inventory.json unchanged.")
    return 0


def cmd_export(args: argparse.Namespace) -> int:
    path = inventory_path()
    try:
        new = build(api.connect()).dumps()
    except ExportError as e:
        raise SystemExit(f"error: {e}") from e
    old = path.read_text() if path.exists() else ""
    if new == old:
        api.info(f"{path.name} is up to date.")
        return 0
    diff = difflib.unified_diff(old.splitlines(True), new.splitlines(True),
                                f"a/{path.name}", f"b/{path.name}")
    sys.stdout.writelines(diff)
    if args.check:
        api.info(f"{path.name} differs from NetBox (diff above).")
        return 1
    path.write_text(new)
    api.info(f"Wrote {path}. Review with `git diff`, then plan the stacks it feeds.")
    return 0


def parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="barn-netbox", description=__doc__, formatter_class=RAW)
    sub = p.add_subparsers(dest="command", required=True)

    s = sub.add_parser("load", help="seed NetBox from device-type YAML, cabling.xlsx and inventory.json",
                       description=sys.modules["barn.netbox.load"].__doc__,
                       epilog="steps, in the order they run:\n" + "\n".join(
                           f"  {n:<14} {h}" for n, (_, _, h) in STEPS.items()),
                       formatter_class=RAW)
    s.add_argument("steps", nargs="*", metavar="STEP",
                   help="steps to run (default: all). They always run in the order below")
    s.add_argument("--cabling", default=str(DEFAULT_CABLING),
                   help=f"the planning spreadsheet (default {DEFAULT_CABLING})")
    s.set_defaults(func=cmd_load)

    s = sub.add_parser("export", help="write inventory.json from NetBox",
                       description=sys.modules["barn.netbox.export"].__doc__, formatter_class=RAW)
    s.add_argument("--check", action="store_true",
                   help="only compare: print the diff and exit 1 if inventory.json is out of date")
    s.set_defaults(func=cmd_export)
    return p


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
