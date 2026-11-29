import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

archive = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    shutil.unpack_archive(archive, root)
    exe = ".exe" if os.name == "nt" else ""
    server, = root.rglob("valkey-server" + exe)
    cli = server.with_name("valkey-cli" + exe)
    assert cli.is_file()
    data = root / "data"
    data.mkdir()
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = str(reservation.getsockname()[1])
    def command(*args):
        return subprocess.check_output([str(cli), "--raw", "-p", port, *args], text=True, timeout=8).strip()
    for recovering in (False, True):
        with (root / "server.log").open("ab") as log:
            child = subprocess.Popen([str(server), "--bind", "127.0.0.1", "--port", port,
                                      "--dir", ".", "--dbfilename", "dump.rdb", "--save", ""],
                                     cwd=data, stdout=log, stderr=log)
        try:
            for attempt in range(40):
                if child.poll() is not None:
                    raise RuntimeError("packaged daemon exited: " + (root / "server.log").read_text(errors="replace")[-700:])
                try:
                    if command("PING") == "PONG":
                        break
                except subprocess.SubprocessError:
                    pass
                time.sleep(0.5)
            else:
                raise RuntimeError("listener never became ready")
            assert "valkey_version:9.0.8" in command("INFO", "server").splitlines()
            if recovering:
                assert command("GET", "qualify") == "908"
            else:
                assert command("SET", "qualify", "908") == "OK"
                if sys.platform.startswith("linux") and "linux-arm64" in archive.name:
                    assert command("BGSAVE") == "Background saving started"
                    for attempt in range(100):
                        info = command("INFO", "persistence").splitlines()
                        if "rdb_bgsave_in_progress:0" in info and (data / "dump.rdb").is_file():
                            assert "rdb_last_bgsave_status:ok" in info
                            break
                        time.sleep(0.1)
                    else:
                        raise RuntimeError("background save did not finish")
                else:
                    assert command("SAVE") == "OK" and (data / "dump.rdb").is_file()
                assert command("DEL", "qualify") == "1"
            command("SHUTDOWN", "NOSAVE")
            assert child.wait(timeout=15) == 0
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()
    print("Verified Valkey 9.0.8 INFO, writes, RDB recovery, restart and shutdown")
