"""Select Codex's writable state and optional local recovery transport."""

import fcntl
import json
import os
from pathlib import Path
import re
import shlex
import stat
import subprocess
import sys
import tomllib


DEFAULTS = {
    "AGENTS.md": ".nixfiles/AGENTS.md",
    "agents/diff-reviewer.toml": "../.nixfiles/agents/diff-reviewer.toml",
}


def portable_home(defaults):
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    if not state.is_absolute() or ".." in state.parts:
        sys.exit("codex: XDG_STATE_HOME must be an absolute path without '..'")

    # Never follow a link while creating state. Serialize first use and reject
    # occupied directories before creating anything inside them.
    flags = os.O_DIRECTORY | os.O_NOFOLLOW
    fd = os.open("/", flags)
    try:
        for part in state.parts[1:]:
            try:
                os.mkdir(part, 0o700, dir_fd=fd)
            except FileExistsError:
                pass
            child = os.open(part, flags, dir_fd=fd)
            os.close(fd)
            fd = child
            info = os.fstat(fd)
            if info.st_uid not in (0, os.getuid()) or (info.st_mode & 0o022 and not info.st_mode & 0o1000):
                sys.exit("codex: unsafe XDG_STATE_HOME ancestor")

        fcntl.flock(fd, fcntl.LOCK_EX)
        root = state / "nixfiles-codex"
        try:
            os.mkdir(root.name, 0o700, dir_fd=fd)
        except FileExistsError:
            info = root.lstat()
            if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
                sys.exit(f"codex: unsafe state directory {root}")
            marker = root / ".nixfiles"
            if not marker.is_symlink() or not re.fullmatch(r"/nix/store/[0-9a-z]{32}-codex-defaults", str(marker.readlink())):
                sys.exit(f"codex: occupied state directory {root}")
            if (root / "agents").is_symlink() or not (root / "agents").is_dir():
                sys.exit(f"codex: unsafe agents directory in {root}")
            for name, link in DEFAULTS.items():
                target = root / name
                if not target.is_symlink() or target.readlink() != Path(link):
                    sys.exit(f"codex: occupied default {target}")
            if marker.readlink() != Path(defaults):
                update = root / ".new-defaults"
                update.symlink_to(defaults)
                update.replace(marker)
        else:
            (root / "agents").mkdir(mode=0o700)
            for name, link in DEFAULTS.items():
                (root / name).symlink_to(link)
            (root / ".nixfiles").symlink_to(defaults)
        return root
    finally:
        os.close(fd)


def read_config(home):
    settings = home / "config.toml"
    if not settings.is_file():
        return {}
    try:
        with settings.open("rb") as stream:
            return tomllib.load(stream)
    except (OSError, ValueError):
        return {}


def eligible_provider(config, proxy):
    provider = config.get("model_provider")
    if not isinstance(provider, str) or not re.fullmatch(r"[A-Za-z0-9_-]+", provider):
        return
    providers = config.get("model_providers")
    if not isinstance(providers, dict):
        return
    entry = providers.get(provider)
    if not isinstance(entry, dict):
        return
    # OAuth and account headers can select a different upstream inside Headroom.
    token = entry.get("experimental_bearer_token")
    if (
        entry.get("base_url") != proxy["upstream"]
        or entry.get("requires_openai_auth") is not False
        or not isinstance(token, str) or not token or "." in token
        or entry.keys() & {"http_headers", "env_http_headers", "env_key", "auth"}
        or "profile" in config
    ):
        return

    return provider


def route(home, settings, args):
    proxy = settings["headroom"]
    config = read_config(home)
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    end = args.index("--") if "--" in args else len(args)
    servers = config.get("mcp_servers", {})
    if not isinstance(servers, dict):
        return
    provider = eligible_provider(config, proxy) if proxy and runtime and "headroom" not in servers else None
    server = servers.get("headroom")
    if server is not None and not isinstance(server, dict):
        return
    replaces_servers = False
    flags = iter(args[:end])
    for arg in flags:
        if arg == "--ignore-user-config":
            server = None
            provider = None
        elif arg.startswith(("--profile", "-p", "--oss", "--local-provider")):
            provider = None
        if arg in ("-c", "--config"):
            value = next(flags, "")
        elif arg.startswith(("-c=", "--config=")):
            value = arg.split("=", 1)[1]
        elif arg.startswith("-c"):
            value = arg[2:]
        else:
            continue
        key, _, raw = value.partition("=")
        key = key.strip()
        if key == "model_provider" and raw.strip().strip('"\'') != provider:
            provider = None
        if key.startswith(("model_providers", "profile", '"', "'")):
            provider = None
        # A table assignment replaces earlier fields at that level. Apply
        # dotted overrides to the latest table in CLI order.
        if key not in ("mcp_servers", "mcp_servers.headroom") and not key.startswith("mcp_servers.headroom."):
            continue
        try:
            override = tomllib.loads("value=" + raw)["value"]
        except tomllib.TOMLDecodeError:
            # Codex accepts unquoted strings when TOML parsing fails.
            override = raw
        if key.startswith("mcp_servers.headroom."):
            if server is None:
                server = {}
            server[key.removeprefix("mcp_servers.headroom.")] = override
        elif not isinstance(override, dict):
            return
        elif key == "mcp_servers":
            replaces_servers = True
            server = override.get("headroom")
            if "headroom" in override and not isinstance(server, dict):
                return
        else:
            server = override

    if server is not None and server.keys() & {"command", "url"}:
        return

    active = (
        provider is not None
        and (Path(runtime) / proxy["readyFile"]).is_file()
        and subprocess.run(
            [*shlex.split(proxy["probe"]), "-o", "/dev/null", proxy["url"] + "/readyz"],
        ).returncode == 0
    )
    if active:
        args[:0] = ["-c", f'model_providers.{provider}.base_url="{proxy["url"]}/v1"']
        end += 2

    # T3 can cache a disabled entry without a transport. Codex still validates
    # it, so supply only an inert command and preserve the caller's opt-out.
    if server is not None and server.get("enabled") is False:
        command = json.dumps(settings["disabledCommand"])
        args[end:end] = ["-c", f"mcp_servers.headroom.command={command}"]
        return
    if not active or replaces_servers or server is not None:
        return

    recovery = {
        "command": proxy["command"],
        "args": ["mcp", "serve", "--proxy-url", proxy["url"]],
        "env": {"HEADROOM_OFFLINE": "1", "HEADROOM_STATELESS": "1"},
        "enabled_tools": ["headroom_retrieve"],
        "startup_timeout_sec": 30,
    }
    args[:0] = ["-c", "mcp_servers.headroom=" + toml_value(recovery)]


def toml_value(value):
    if isinstance(value, dict):
        return "{" + ",".join(f"{k}={toml_value(v)}" for k, v in value.items()) + "}"
    return json.dumps(value)


def main(settings, args):
    if os.environ.get("NIXFILES_CODEX_MANAGED") == "1":
        home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    else:
        try:
            home = portable_home(settings["defaults"])
        except OSError as error:
            sys.exit(f"codex: cannot prepare private state ({error}). Set XDG_STATE_HOME to a writable directory.")
        os.environ["CODEX_HOME"] = str(home)

    if settings["path"]:
        os.environ["PATH"] = os.pathsep.join(filter(None, [settings["path"], os.getenv("PATH")]))
    route(home, settings, args)
    os.execv(settings["command"], ["codex", *args])


if __name__ == "__main__":
    main(json.loads(Path(sys.argv[1]).read_text()), sys.argv[2:])
