"""Validate explicit D-Bus ownership without silently removing activation."""
import configparser
from pathlib import Path
import sys

SCOPES = {
    "system": ("share/dbus-1/system-services", "etc/dbus-1/system.d", "share/dbus-1/system.d"),
    "session": ("share/dbus-1/services", "etc/dbus-1/session.d", "share/dbus-1/session.d"),
}


def inventory(roots):
    services = {}
    policies = set()
    errors = []
    for scope, (service_dir, *policy_dirs) in SCOPES.items():
        for root in roots:
            for path in sorted((root / service_dir).glob("*.service")):
                try:
                    parser = configparser.ConfigParser(interpolation=None, strict=True)
                    parser.optionxform = str
                    payload = path.read_bytes()
                    parser.read_string(payload.decode("utf-8"))
                    name = parser["D-BUS Service"]["Name"]
                    if not name:
                        raise ValueError("empty Name")
                except (OSError, UnicodeError, KeyError, ValueError, configparser.Error) as exc:
                    errors.append(f"invalid service {path}: {exc}")
                    continue
                key = (scope, name)
                if key in services:
                    prior, _ = services[key]
                    errors.append(f"duplicate activation {scope}/{name}: {prior} and {path}")
                else:
                    services[key] = (path, payload)
            for directory in policy_dirs:
                for path in sorted((root / directory).glob("*.conf")):
                    policies.add((scope, directory, path.name, path.read_bytes()))
    return services, policies, errors


def main():
    old, old_policies, old_errors = inventory([Path(sys.argv[1])])
    new, new_policies, new_errors = inventory([Path(p) for p in sys.argv[2:]])
    errors = old_errors + new_errors
    for key, (path, payload) in old.items():
        if key not in new:
            errors.append(f"missing activation {key}: {path}; declare its provider in services.dbus.packages")
        elif new[key][1] != payload:
            errors.append(f"changed activation {key}: {path} -> {new[key][0]}")
    for scope, directory, filename, _ in old_policies - new_policies:
        errors.append(f"missing policy {scope}/{directory}/{filename}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"D-Bus activation contract: {len(old)} legacy names retained, {len(new)} unique explicit names")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
