"""Processo real do uvicorn: fluxo de eventos, reinício e código de instalação no registro."""
import os
import re
import socket
import subprocess
import sys
import time
import uuid
from pathlib import Path

import fakes
import httpx
from conftest import COMP


def boot(tmp_path, port):
    env = {k: v for k, v in os.environ.items() if not k.startswith("SONORA_")} | {"SONORA_DATA_DIR": str(tmp_path / "d")}
    log = open(tmp_path / "log", "a")
    p = subprocess.Popen([sys.executable, "-m", "uvicorn", "sonora.main:app", "--port", str(port)], cwd=Path(__file__).parents[1], env=env, stdout=log, stderr=log)
    for _ in range(200):
        try:
            httpx.get(f"http://127.0.0.1:{port}/health")
            return p
        except httpx.HTTPError:
            time.sleep(0.05)
    raise AssertionError((tmp_path / "log").read_text())


def test_events_and_kill(tmp_path, fake_url):
    fakes.reset()
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    p = boot(tmp_path, port)
    try:
        code = re.search(r"instalação: (\w+)", (tmp_path / "log").read_text()).group(1)
        c = httpx.Client(base_url=f"http://127.0.0.1:{port}", timeout=20)
        tok = c.post("/auth/register", json={"name": "Ana", "email": "a@b.co", "password": "senha-forte", "setup_code": code}).json()["access_token"]
        c.headers["Authorization"] = f"Bearer {tok}"
        c.put("/providers/ace_step", json={"base_url": f"{fake_url}/ace"})
        fakes.state["ready_after"] = 2
        got = []
        with c.stream("GET", "/events") as r:
            assert r.headers["content-type"].startswith("text/event-stream")
            lines = r.iter_lines()
            assert next(lines) == "retry: 3000"
            c.post("/generations", json={"id": str(uuid.uuid4()), "provider": "ace_step", "composition": COMP})
            for line in lines:
                if m := re.search(r'"status": "(\w+)"', line):
                    got.append(m.group(1))
                    if m.group(1) == "completed":
                        break
        assert "generating" in got
        # queda brusca no meio da geração
        fakes.reset()
        fakes.state["ready_after"] = 10**6
        tid = str(uuid.uuid4())
        c.post("/generations", json={"id": tid, "provider": "ace_step", "composition": COMP})
        while not fakes.state["polls"]:
            time.sleep(0.05)
        p.kill()
        p.wait()
        fakes.state["ready_after"] = 0
        p = boot(tmp_path, port)
        for _ in range(100):
            t = c.get(f"/generations/{tid}").json()
            if t["status"] == "completed":
                break
            time.sleep(0.1)
        assert t["status"] == "completed" and len([x for x in fakes.state["calls"] if x[0] == "ace"]) == 1
    finally:
        p.kill()
        p.wait()
