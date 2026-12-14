"""Read-only evidence of runtime desktop protocol consumers.

No connects to observed sockets, no D-Bus traffic capture, no audio probes,
no process argv/environment, no clipboard content. ss uses SOCK_DIAG where
available; missing peer inodes are explicitly incomplete, never proof of
absence. A D-Bus connection proves only bus membership, not a method call.
"""
import os
import pwd
import re
from pathlib import Path

# These paths are protocol names for the selected desktop UID, not a global
# filesystem scan. Keep output labels independent of actual socket names.
SERVICES = {
    "org.freedesktop.portal.Desktop",
    "org.freedesktop.portal.Documents",
    "org.freedesktop.impl.portal.PermissionStore",
    "org.freedesktop.impl.portal.desktop.jay",
    "org.freedesktop.impl.portal.desktop.gtk",
    "org.freedesktop.impl.portal.desktop.skwir",
    "org.freedesktop.impl.portal.desktop.gnome-keyring",
    "org.freedesktop.secrets",
    "org.gnome.keyring",
    "ca.desrt.dconf",
    "org.freedesktop.Notifications",
}

def endpoint(path, uid):
    # /var/run is an alias for /run on NixOS.
    prefix = f"/run/user/{uid}/"
    path = re.sub(r"^/var/run/", "/run/", path)
    if not path.startswith(prefix):
        return None
    relative = path[len(prefix):]
    if re.fullmatch(r"wayland-[0-9]+\.jay", relative):
        return "jay_privileged_wayland"
    if re.fullmatch(r"wayland-[0-9]+", relative):
        return "wayland_regular_or_tagged"
    if re.fullmatch(r"pipewire-[0-9]+", relative):
        return "pipewire_native"
    return {
        "pulse/native": "pulseaudio_protocol",
        "bus": "session_dbus",
        "gcr/ssh": "gcr_ssh_agent",
        "keyring/ssh": "keyring_ssh_agent",
        "ssh-agent": "ssh_agent",
    }.get(relative)


def parse_ss(stdout):
    rows = []
    skipped = 0
    for line in stdout.splitlines():
        if not line.strip():
            continue
        parts = line.split(None, 8)
        # Numeric socket inode columns are essential for joining both ends.
        # Do not guess when ss renders an unexpected/ambiguous path.
        if (len(parts) < 8 or not parts[0].startswith("u_")
                or not all(parts[i].isdecimal() for i in (2, 3, 5, 7))):
            skipped += 1
            continue
        owner_text = parts[8] if len(parts) > 8 else ""
        names = {int(pid): name for name, pid in re.findall(
            r'\("([^"\r\n]*)",pid=(\d+),fd=\d+\)', owner_text)}
        owners = sorted({int(x) for x in re.findall(r"\bpid=(\d+),fd=\d+", owner_text)})
        rows.append({
            "type": parts[0], "state": parts[1], "local": parts[4],
            "inode": int(parts[5]), "peer_address": parts[6],
            "peer_inode": int(parts[7]), "pids": owners, "names": names,
        })
    return rows, skipped


def socket_evidence(stdout, uid, processes=()):
    rows, skipped = parse_ss(stdout)
    # Multiple rows for the same inode can be ambiguous on a racy dump.
    by_inode = {}
    for row in rows:
        by_inode.setdefault(row["inode"], []).append(row)
    process_names = {r["pid"]: r["comm"] for r in processes}
    def owners(row):
        return [{"pid": pid, "comm": process_names.get(pid, row["names"].get(pid))} for pid in row["pids"]]
    groups = {}
    for row in rows:
        name = endpoint(row["local"], uid)
        if name is None:
            continue
        group = groups.setdefault(name, {"listeners": [], "connections": []})
        if row["state"] == "LISTEN":
            group["listeners"].append({"owners": owners(row)})
        elif row["state"] == "ESTAB":
            peers = by_inode.get(row["peer_inode"], [])
            # Require a reciprocal inode relationship; do not infer peers by
            # process name, same UID, same address or library linkage.
            peer = peers[0] if row["peer_inode"] and len(peers) == 1 else None
            if peer is None or peer["peer_inode"] != row["inode"] or peer["state"] != "ESTAB":
                peer = None
            group["connections"].append({
                "server_owners": owners(row),
                "peer_matched": peer is not None,
                "peer_owners": owners(peer) if peer else [],
            })
    # Deliberately exclude arbitrary socket paths, raw ss lines and FDs.
    return {"endpoints": groups, "unparsed_rows": skipped,
            "scope": "Known filesystem socket names for selected UID only; unnamed/custom paths and short-lived requests may be missed. Owners are sampled; no atomic PID identity guarantee."}


def selected_user():
    if os.geteuid() != 0:
        return os.geteuid()
    uid = os.environ.get("SUDO_UID", "")
    if uid.isdecimal() and int(uid) > 0:
        try:
            pwd.getpwuid(int(uid))
            return int(uid)
        except KeyError:
            pass
    return None


def session_prefix(uid, runtime=Path("/run/user")):
    """Use the selected non-root user's runtime directory for all session queries."""
    if uid is None or uid <= 0:
        return None
    directory = runtime / str(uid)
    if os.geteuid() == 0:
        try:
            user = pwd.getpwuid(uid)
        except KeyError:
            return None
        prefix = ["runuser", "-u", user.pw_name, "--", "env", "-i",
                  "HOME=" + user.pw_dir, "PATH=/run/current-system/sw/bin"]
    else:
        if uid != os.geteuid():
            return None
        prefix = ["env"]
    return prefix + ["XDG_RUNTIME_DIR=" + str(directory),
                     "DBUS_SESSION_BUS_ADDRESS=unix:path=" + str(directory / "bus")]


def bus_names(stdout):
    names = {}
    for line in stdout.splitlines():
        parts = line.split()
        if parts and parts[0] in SERVICES:
            names[parts[0]] = int(parts[1]) if len(parts) > 1 and parts[1].isdecimal() else None
    return names


def bus_evidence(uid, command, runtime=Path("/run/user")):
    # Avoid starting a session bus simply to audit it.
    directory = runtime / str(uid)
    if not (directory / "bus").is_socket():
        return {"unavailable": "Selected user session bus socket not present"}
    prefix = session_prefix(uid, runtime)
    if prefix is None:
        return {"unavailable": "Selected desktop user disappeared"}
    result = {}
    for mode in ("acquired", "activatable"):
        data = command(prefix + ["busctl", "--user", "--no-pager", "--no-legend", "--" + mode, "list"], timeout=5)
        if data.get("exit_code") != 0:
            result[mode] = {"unavailable": "busctl query failed", "exit_code": data.get("exit_code")}
        else:
            result[mode] = {"names": bus_names(data["stdout"])}
    return result


def collect_paths(command, processes=(), uid=None):
    if uid is None:
        uid = selected_user()
    if uid is None:
        return {"unavailable": "Invoke as desktop user or through sudo with a non-root SUDO_UID"}
    data = command(["ss", "-xapnH"], timeout=8)
    if data.get("exit_code") != 0:
        sockets = {"unavailable": "UNIX socket diagnostic query failed", "exit_code": data.get("exit_code")}
    else:
        sockets = socket_evidence(data["stdout"], uid, processes)
        # Some ss versions fall back to /proc/net/unix if SOCK_DIAG is denied.
        # They can exit zero but lack peer inodes/owners. Report degradation.
        sockets["diagnostic_warning"] = bool(data.get("stderr", "").strip())
    return {"schema_version": 1, "desktop_uid": uid, "unix_sockets": sockets,
            "session_bus": bus_evidence(uid, command),
            "interpretation": "Positive socket relationships are runtime evidence; missing observations are not proof of unused APIs. D-Bus names are owner/activation registrations, not caller attribution. No payloads or app data captured."}


def activation_transitions(inventory):
    """systemd unit transition times, not client-observed readiness/latency."""
    result = {}
    for unit in inventory.get("units", []):
        name = unit.get("Id", "")
        if not name.endswith(".service") or unit.get("ActiveState") != "active":
            continue
        start = unit.get("InactiveExitTimestampMonotonic", "")
        end = unit.get("ActiveEnterTimestampMonotonic", "")
        if start.isdecimal() and end.isdecimal() and 0 < int(start) <= int(end):
            result[name] = {"unit_transition_ms": (int(end) - int(start)) / 1000,
                            "type": unit.get("Type")}
    return result
