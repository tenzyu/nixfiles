"""Exercise real cclip binaries with only ext_data_control_manager_v1 advertised.

The peer is a synthetic Wayland server over an inherited socketpair, with a
temporary database. No real display, history, or clipboard is accessed.
"""
import array
import collections
import os
from pathlib import Path
import select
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
            with sqlite3.connect(db,timeout=.5) as conn:
                rows=conn.execute("select id,data from history order by id").fetchall()
            if [v for _,v in rows] == expected:
                return rows
        except sqlite3.OperationalError:
            pass
        time.sleep(.025)
    raise AssertionError("unexpected history")

def main():
    binary = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as d:
        root=Path(d)
        db=root/"test.sqlite3"
        one="native clipboard 日本語\nline 2".encode()
        two=b"primary selection"
        peer,child=launch([str(binary/"cclipd"),"-d",str(db),"-t","text/*","-p"],root)
        try:
            peer.handshake()
            peer.capture(0xff000000,one)
            history(db,[one])
            peer.capture(0xff000001,two,primary=True)
            history(db,[one,two])
            peer.capture(0xff000002,b"never store",secret=True)
            # A following committed offer proves the secret handler finished.
            three=b"after secret"
            peer.capture(0xff000003,three)
            history(db,[one,two,three])
        finally:
            finish(peer,child,stop=True)
        rows=history(db,[one,two,three])
        for primary,(row,payload) in zip((False,True),rows):
            argv=[str(binary/"cclip"),"-d",str(db),"copy","-f"]
            if primary:
                argv.append("-p")
            argv.append(str(row))
            peer,child=launch(argv,root)
            try:
                peer.restore(payload,primary)
            finally:
                finish(peer,child)
        print("PASS ext-only registry, normal/PRIMARY capture and restore, FD transfer, secret exclusion")

if __name__ == "__main__":
    main()
