"""Exercise real cclip binaries with only ext_data_control_manager_v1 advertised.

The peer is a synthetic Wayland server over an inherited socketpair, with a
temporary database. No real display, history, or clipboard is accessed.
"""
import array
import collections
from contextlib import closing
import fcntl
import os
from pathlib import Path
import select
import shutil
import socket
import sqlite3
import struct
import subprocess
import sys
import tempfile
import time

TEXT = "text/plain;charset=utf-8"
HINT = "x-kde-passwordManagerHint"
EXT = "ext_data_control_manager_v1"

def words(*values):
    return struct.pack("=" + "I"*len(values), *values)

def string(value):
    data = value.encode() + b"\0"
    return words(len(data)) + data + b"\0" * (-len(data) % 4)

def decode(data, offset=0):
    n, = struct.unpack_from("=I", data, offset)
    start = offset + 4
    assert n and start+n <= len(data) and data[start+n-1] == 0
    return data[start:start+n-1].decode(), start + ((n+3)&~3)

class Peer:
    def __init__(self, sock):
        self.sock = sock
        self.buffer = bytearray()
        self.fds = collections.deque()
        self.registry = self.seat = self.manager = self.device = self.source = None
        self.bound = {}
        self.retired_offers = set()
        self.deadline = time.monotonic() + 15

    def send(self, obj, op, data=b"", fd=None):
        raw = words(obj, ((len(data)+8)<<16)|op) + data
        if fd is None:
            self.sock.sendall(raw)
        else:
            sent = self.sock.sendmsg([raw], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i",[fd]))])
            self.sock.sendall(raw[sent:])

    def recv(self):
        while True:
            if len(self.buffer) >= 8:
                obj, word = struct.unpack_from("=II", self.buffer)
                n = word >> 16
                assert n >= 8 and n % 4 == 0
                if len(self.buffer) >= n:
                    data = bytes(self.buffer[8:n])
                    del self.buffer[:n]
                    return obj, word & 0xffff, data
            self.sock.settimeout(max(.001,self.deadline-time.monotonic()))
            raw, ancillary, flags, _ = self.sock.recvmsg(65536, socket.CMSG_SPACE(64))
            assert raw, "client disconnected"
            assert not flags & socket.MSG_CTRUNC
            for level, kind, payload in ancillary:
                if level == socket.SOL_SOCKET and kind == socket.SCM_RIGHTS:
                    fds = array.array("i")
                    fds.frombytes(payload[:len(payload)-len(payload)%fds.itemsize])
                    self.fds.extend(fds)
            self.buffer.extend(raw)

    def common(self, obj, op, data):
        if obj == 1 and op == 1:
            self.registry, = struct.unpack("=I",data)
            self.send(self.registry,0,words(10)+string("wl_seat")+words(2))
            self.send(self.registry,0,words(11)+string(EXT)+words(1))
        elif obj == 1 and op == 0:
            callback, = struct.unpack("=I",data)
            self.send(callback,0,words(0))
            self.send(1,1,words(callback))
        elif obj == self.registry and op == 0:
            name, = struct.unpack_from("=I",data)
            iface, offset = decode(data,4)
            ver, new = struct.unpack_from("=II",data,offset)
            if name == 10:
                assert iface == "wl_seat" and ver in (1,2)
                self.seat = new
            else:
                assert name == 11 and iface == EXT and ver == 1
                self.manager = new
            self.bound[iface] = ver
        elif obj == self.manager and op == 1:
            self.device, seat = struct.unpack("=II",data)
            assert seat == self.seat
        elif obj == self.manager and op == 0:
            self.source, = struct.unpack("=I",data)
        else:
            return False
        return True

    def handshake(self):
        while self.device is None:
            req = self.recv()
            assert self.common(*req), req
        assert self.bound[EXT] == 1

    def capture(self, offer, payload, primary=False, secret=False):
        self.send(self.device,0,words(offer))
        self.send(offer,0,string(TEXT))
        if secret:
            self.send(offer,0,string(HINT))
        self.send(self.device,3 if primary else 1,words(offer))
        seen = []
        while True:
            obj, op, data = self.recv()
            if self.common(obj,op,data):
                continue
            # Destroy requests may be buffered until a later display flush.
            # A receive on a retired secret offer is still a test failure.
            if obj in self.retired_offers:
                assert op == 1, (obj,op)
                continue
            assert obj == offer and op == 0 and self.fds, (obj,op)
            mime, _ = decode(data)
            seen.append(mime)
            fd = self.fds.popleft()
            try:
                os.write(fd,b"secret" if mime == HINT else payload)
            finally:
                os.close(fd)
            break
        assert seen == ([HINT] if secret else [TEXT]), seen
        self.retired_offers.add(offer)

    def restore(self, payload, primary):
        self.handshake()
        offered = False
        while True:
            obj,op,data = self.recv()
            if self.common(obj,op,data):
                continue
            if obj == self.source and op == 0:
                mime,_ = decode(data)
                assert mime == TEXT
                offered = True
            else:
                assert obj == self.device and op == (2 if primary else 0)
                assert offered and data == words(self.source)
                break
        r,w = os.pipe()
        try:
            try:
                self.send(self.source,0,string(TEXT),fd=w)
            finally:
                os.close(w)
            assert select.select([r],[],[],5)[0], "no selection payload"
            assert os.read(r,4096) == payload
        finally:
            os.close(r)
        self.send(self.source,1)

    def close(self):
        while self.fds:
            os.close(self.fds.popleft())
        self.sock.close()

def launch(argv, directory):
    a,b = socket.socketpair(socket.AF_UNIX,socket.SOCK_STREAM)
    env = {**os.environ,"WAYLAND_SOCKET":str(b.fileno()),"XDG_DATA_HOME":str(directory),
           "XDG_RUNTIME_DIR":str(directory)}
    env.pop("WAYLAND_DISPLAY",None)
    env.pop("DISPLAY",None)
    try:
        child = subprocess.Popen(argv,env=env,pass_fds=(b.fileno(),),
                                 stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
    except BaseException:
        a.close()
        raise
    finally:
        b.close()
    return Peer(a),child

def finish(peer,child,stop=False):
    try:
        if stop and child.poll() is None:
            child.terminate()
        _, errors = child.communicate(timeout=5)
        assert child.returncode == 0,(child.returncode,errors.decode(errors="replace"))
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()
        peer.close()

def history(db,expected):
    deadline=time.monotonic()+5
    while time.monotonic()<deadline:
        try:
            with closing(sqlite3.connect(db,timeout=.5)) as conn:
                rows=conn.execute("select id,data from history order by id").fetchall()
            if [v for _,v in rows] == expected:
                return rows
        except sqlite3.OperationalError:
            pass
        time.sleep(.025)
    raise AssertionError("unexpected history")

def snapshot(db, destination):
    with closing(sqlite3.connect(db)) as source, closing(sqlite3.connect(destination)) as target:
        source.backup(target)
        assert target.execute("PRAGMA journal_mode=WAL").fetchone() == ("wal",)
    destination.chmod(0o640)
    return destination.read_bytes(), destination.stat().st_mode


def storage_races(backend, db, rows):
    row = rows[0][0]
    # Model the instant after launcher validation with a real inherited
    # directory. Swap names before the native client opens SQLite.
    root = db.parent.parent
    directory = root / "checked"
    directory.mkdir(mode=0o700)
    victim = root / "other history"
    original, mode = snapshot(db, victim)
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
    try:
        def delete():
            return subprocess.run(
                [backend, "delete", str(row)], pass_fds=(fd,), timeout=5,
                env={"NIXFILES_CCLIP_DB": f"/proc/self/fd/{fd}/db.sqlite3"},
                capture_output=True,
            )

        history_file = directory / db.name
        # A renamed directory remains the history owner even if its old
        # pathname now contains another valid database.
        shutil.copyfile(victim, history_file)
        pinned = root / "pinned"
        directory.rename(pinned)
        directory.mkdir()
        shutil.copyfile(victim, history_file)
        result = delete()
        assert result.returncode == 0, result
        assert history_file.read_bytes() == original
        with closing(sqlite3.connect(pinned / db.name)) as conn:
            assert conn.execute("select id,data from history order by id").fetchall() == rows[1:]

        shutil.copyfile(victim, pinned / db.name)
        for suffix in ("-wal", "-shm", ""):
            for link in ("symlink_to", "hardlink_to"):
                entry = pinned / (db.name + suffix)
                entry.unlink(missing_ok=True)
                getattr(entry, link)(victim)
                result = delete()
                assert result.returncode != 0, (entry, link, result)
                assert victim.read_bytes() == original
                assert victim.stat().st_mode == mode
                entry.unlink(missing_ok=True)
    finally:
        os.close(fd)


def picker_conflict(picker, root):
    runtime = root / "runtime"
    runtime.mkdir(mode=0o700)
    victim = root / "unrelated lock"
    victim.write_text("keep")
    lock = runtime / "cclip-picker.lock"
    env = dict(HOME=str(root), XDG_RUNTIME_DIR=str(runtime), XDG_DATA_HOME=str(root / "empty"),
               DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", PATH="")
    directory = os.open(runtime, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(directory, fcntl.LOCK_EX)
        for link in ("symlink_to", "hardlink_to"):
            getattr(lock, link)(victim)
            subprocess.run([picker], env=env, check=True, timeout=5)
            assert victim.read_text() == "keep"
            assert not (root / "empty").exists()
            lock.unlink()
    finally:
        os.close(directory)


def main():
    binary = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as d:
        root=Path(d)
        db=root/"nixfiles-cclip/db.sqlite3"
        one="native clipboard 日本語\nline 2".encode()
        two=b"primary selection"
        peer,child=launch([str(binary/"cclipd"),"-t","text/*","-p"],root)
        try:
            peer.handshake()
            peer.capture(0xff000000,one)
            history(db,[one])
            # Leave a valid replacement at the running daemon's original path.
            pinned = root / "capturing"
            db.parent.rename(pinned)
            db.parent.mkdir(mode=0o700)
            original, mode = snapshot(pinned / db.name, db)
            peer.capture(0xff000001,two,primary=True)
            history(pinned / db.name, [one, two])
            peer.capture(0xff000002,b"never store",secret=True)
            # A following committed offer proves the secret handler finished.
            three=b"after secret"
            peer.capture(0xff000003,three)
            history(pinned / db.name, [one, two, three])
        finally:
            finish(peer,child,stop=True)
        assert db.read_bytes() == original and db.stat().st_mode == mode
        assert list(db.parent.iterdir()) == [db]
        db.parent.rename(root / "replacement")
        pinned.rename(db.parent)
        rows=history(db,[one,two,three])
        for primary,(row,payload) in zip((False,True),rows):
            argv=[str(binary/"cclip"),"copy","-f"]
            if primary:
                argv.append("-p")
            argv.append(str(row))
            peer,child=launch(argv,root)
            try:
                peer.restore(payload,primary)
            finally:
                finish(peer,child)
        storage_races(sys.argv[2], db, rows)
        if len(sys.argv) > 3:
            picker_conflict(sys.argv[3], root)
        print("PASS ext-only registry, normal/PRIMARY capture and restore, FD transfer, secret exclusion")

if __name__ == "__main__":
    main()
