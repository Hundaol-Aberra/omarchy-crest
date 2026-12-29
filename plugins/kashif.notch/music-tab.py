#!/usr/bin/python3
"""Local bridge. Only send the clicked track to the Chrome extension."""
import json
import os
from pathlib import Path
import socket
import select
import struct
import sys

runtime = Path(os.environ["XDG_RUNTIME_DIR"])
address = runtime / f"notch-music-{os.getpid()}.sock"


def host():
    os.umask(0o077)
    with socket.socket(socket.AF_UNIX) as server:
        address.unlink(missing_ok=True)
        server.bind(str(address))
        server.listen(2)
        try:
            while server in select.select([server, sys.stdin.buffer], [], [])[0]:
                client, _ = server.accept()
                with client:
                    client.settimeout(2)
                    try:
                        data = client.makefile("rb").readline(16384)
                        if not data.endswith(b"\n"):
                            continue
                        sys.stdout.buffer.write(struct.pack("=I", len(data)) + data)
                        sys.stdout.buffer.flush()
                        size, = struct.unpack("=I", sys.stdin.buffer.read(4))
                        if size > 256:
                            break
                        ok = json.loads(sys.stdin.buffer.read(size)).get("focused")
                        client.sendall(b"1" if ok else b"0")
                    except OSError:
                        continue
        finally:
            address.unlink(missing_ok=True)


def request():
    data = json.dumps(dict(title=sys.argv[2], artist=sys.argv[3])).encode() + b"\n"
    for path in runtime.glob("notch-music-*.sock"):
        with socket.socket(socket.AF_UNIX) as client:
            client.settimeout(2)
            try:
                client.connect(str(path))
                client.sendall(data)
                if client.recv(1) == b"1":
                    return 0
            except OSError:
                continue
    return 1


if __name__ == "__main__":
    if sys.argv[1] == "focus":
        sys.exit(request())
    host()
