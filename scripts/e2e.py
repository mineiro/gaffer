#!/usr/bin/env python3
"""Cross-platform live end-to-end integration test using gaffer-sim."""
import json
import os
import pty
import select
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

BIN = sys.argv[1] if len(sys.argv) > 1 else os.path.abspath("build/release")
TMP = tempfile.mkdtemp(prefix="gaffer-e2e-")
SOCK = os.path.join(TMP, "gafferd.sock")
CFG = os.path.join(TMP, "config.toml")
SIM_LOG = os.path.join(TMP, "sim.jsonl")
MANIFEST = os.path.join(TMP, "manifest.json")
BASE_PORT = 29123

sim = None
daemon = None


def cli(*args, check=True):
    env = dict(os.environ, GAFFER_SOCKET=SOCK, GAFFERD_BIN=os.path.join(BIN, "gafferd"))
    p = subprocess.run(
        [os.path.join(BIN, "gaffer"), "--socket", SOCK, *args],
        capture_output=True,
        text=True,
        env=env,
        timeout=15,
    )
    if check and p.returncode != 0:
        raise AssertionError(
            f"CLI {args} failed rc={p.returncode}\nstdout={p.stdout}\nstderr={p.stderr}"
        )
    return p


def http_req(port, method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Content-Type": "application/json"} if data else {}
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}{path}", data=data, method=method, headers=headers
    )
    with urllib.request.urlopen(req, timeout=5) as r:
        return r.status, json.loads(r.read().decode())


try:
    sim = subprocess.Popen(
        [
            os.path.join(BIN, "gaffer-sim"),
            "--base-port",
            str(BASE_PORT),
            "--latency-ms",
            "5",
            "--log",
            SIM_LOG,
            "--manifest",
            MANIFEST,
            "--no-mdns",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    for _ in range(40):
        if os.path.exists(MANIFEST):
            break
        time.sleep(0.1)
    assert os.path.exists(MANIFEST), "sim manifest missing"
    with open(MANIFEST, encoding="utf-8") as f:
        raw = json.load(f)
    devices = raw["devices"] if isinstance(raw, dict) and "devices" in raw else raw
    assert len(devices) == 5

    d_args = [os.path.join(BIN, "gafferd"), "--socket", SOCK, "--config", CFG, "--no-mdns"]
    for d in devices:
        d_args += ["--device", f"127.0.0.1:{d['port']}"]
    daemon = subprocess.Popen(d_args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    desk = None
    for _ in range(60):
        p = cli("list", "--json", check=False)
        if p.returncode == 0:
            arr = json.loads(p.stdout)
            if len([x for x in arr if not x.get("group") and x.get("online")]) == 5:
                desk = arr
                break
        time.sleep(0.15)
    assert desk is not None, "daemon did not bring all 5 simulated devices online"

    assert "5 of 5 online" in cli("list").stdout
    assert "battery" in cli("info", "mini").stdout.lower()
    assert "Neo" in cli("info", "neo").stdout

    for bad_arg in ("4200%", "9000k", "+10", "500"):
        bad = cli("set", bad_arg, check=False)
        assert bad.returncode != 0 and "no light matches" not in bad.stderr.lower()

    cli("on", "left", "65%", "4400k")
    cli("on", "right", "50%", "4400k")
    cli("on", "strip", "#ff6600", "80%")
    time.sleep(0.3)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Left"]["brightness"] == 65
    assert arr["Elgato Key Light Left"]["kelvin"] == 4400
    strip = arr["Elgato Light Strip Pro"]
    assert strip["colorMode"] == "hsv" and strip["hue"] == 24 and strip["saturation"] == 100
    strip_port = [d["port"] for d in devices if "Strip" in d["name"]][0]
    _, hw_strip = http_req(strip_port, "GET", "/elgato/lights")
    assert hw_strip["lights"][0]["hue"] == 24

    cli("link", "left", "right")
    cli("set", "left", "+10%")
    time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Left"]["brightness"] == 75
    assert arr["Elgato Key Light Right"]["brightness"] == 60
    cli("link", "level", "left", "55")
    time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Left"]["brightness"] == 55
    assert arr["Elgato Key Light Right"]["brightness"] == 40
    cli("set", "--alone", "right", "30%")
    time.sleep(1.1)

    cli("scene", "save", "studio-cam")
    cli("off", "all")
    time.sleep(1.1)
    cli("scene", "studio-cam")
    time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Left"]["on"] and arr["Elgato Key Light Right"]["brightness"] == 30
    cli("back")
    time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert not arr["Elgato Key Light Left"]["on"]
    cli("scene", "studio-cam")
    time.sleep(0.25)

    cli("option", "tungsten", "TRUE")
    cli("option", "nod", "on")
    cli("identify", "left")

    mini_port = [d["port"] for d in devices if "Mini" in d["name"]][0]
    http_req(mini_port, "PUT", "/_sim/battery", {"powerSource": 1, "level": 92.5, "status": 1})
    cli("settings", "mini", "--studio-mode", "on", "--min-battery", "20")
    time.sleep(0.25)
    mini_settings = cli("settings", "mini", "--json").stdout
    assert '"bypass_battery": true' in mini_settings or '"bypass_battery":true' in mini_settings

    wb = json.loads(cli("watch", "--waybar", "--once").stdout.strip())
    sb = json.loads(cli("watch", "--sketchybar", "--once").stdout.strip())
    assert "text" in wb and "label" in sb

    mcp_in = "\n".join(
        [
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "method": "initialize",
                    "params": {
                        "protocolVersion": "2025-11-25",
                        "capabilities": {},
                        "clientInfo": {"name": "e2e", "version": "1.0"},
                    },
                }
            ),
            json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}),
            json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}}),
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {
                        "name": "set_light",
                        "arguments": {
                            "selector": "neo",
                            "power": "on",
                            "brightness": 77,
                            "kelvin": 5200,
                        },
                    },
                }
            ),
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 4,
                    "method": "resources/read",
                    "params": {"uri": "gaffer://desk"},
                }
            ),
        ]
    ) + "\n"
    mcp_p = subprocess.run(
        [os.path.join(BIN, "gaffer-mcp"), "--socket", SOCK],
        input=mcp_in,
        capture_output=True,
        text=True,
        timeout=15,
    )
    assert mcp_p.returncode == 0
    mcp_lines = [json.loads(line) for line in mcp_p.stdout.strip().splitlines() if line.strip()]
    assert len(mcp_lines[1]["result"]["tools"]) == 22
    assert not mcp_lines[2]["result"].get("isError")
    time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Neo"]["brightness"] == 77

    right_port = [d["port"] for d in devices if "Right" in d["name"]][0]
    http_req(right_port, "POST", "/_sim/offline")
    for _ in range(4):
        cli("refresh", "right")
        time.sleep(0.25)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert not arr["Elgato Key Light Right"]["online"]
    http_req(right_port, "POST", "/_sim/online")
    cli("refresh", "right")
    time.sleep(0.35)
    arr = {x["name"]: x for x in json.loads(cli("list", "--json").stdout)}
    assert arr["Elgato Key Light Right"]["online"]

    master_fd, slave_fd = pty.openpty()
    tui_p = subprocess.Popen(
        [os.path.join(BIN, "gaffer-tui"), "--socket", SOCK],
        stdin=slave_fd,
        stdout=slave_fd,
        stderr=slave_fd,
        env=dict(os.environ, TERM="xterm-256color"),
    )
    os.close(slave_fd)
    time.sleep(0.5)
    os.write(master_fd, b"q")
    chunks = []
    deadline = time.time() + 4
    while time.time() < deadline:
        r, _, _ = select.select([master_fd], [], [], 0.1)
        if r:
            try:
                chunk = os.read(master_fd, 4096)
                if not chunk:
                    break
                chunks.append(chunk)
            except OSError:
                break
        if tui_p.poll() is not None:
            break
    os.close(master_fd)
    assert tui_p.wait(timeout=3) == 0
    assert b"GAFFER" in b"".join(chunks)

    cli("daemon", "stop")
    daemon.wait(timeout=5)
    assert not os.path.exists(SOCK)
    assert os.path.exists(CFG)
    with open(CFG, encoding="utf-8") as f:
        cfg_text = f.read()
    assert "studio-cam" in cfg_text and "tungsten = true" in cfg_text

    # Zero-config UDP multicast mDNS discovery test
    sim.terminate()
    sim.wait(timeout=3)
    sim = subprocess.Popen(
        [
            os.path.join(BIN, "gaffer-sim"),
            "--base-port",
            "29223",
            "--mdns-port",
            "25353",
            "--multicast",
            "--latency-ms",
            "5",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    sock2 = os.path.join(TMP, "gafferd-mdns.sock")
    cfg2 = os.path.join(TMP, "config-mdns.toml")
    daemon = subprocess.Popen(
        [os.path.join(BIN, "gafferd"), "--socket", sock2, "--config", cfg2, "--mdns-port", "25353"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    mdns_ok = False
    for _ in range(40):
        p = subprocess.run(
            [os.path.join(BIN, "gaffer"), "--socket", sock2, "list", "--json"],
            capture_output=True,
            text=True,
        )
        if p.returncode == 0:
            arr = json.loads(p.stdout)
            if len([x for x in arr if not x.get("group") and x.get("online")]) == 5:
                mdns_ok = True
                break
        time.sleep(0.25)
    assert mdns_ok, "mDNS auto-discovery failed"
    subprocess.run([os.path.join(BIN, "gaffer"), "--socket", sock2, "daemon", "stop"], check=True)
    daemon.wait(timeout=5)

    print("ALL 15 E2E CHECKS PASSED")
finally:
    if daemon and daemon.poll() is None:
        daemon.terminate()
        try:
            daemon.wait(timeout=3)
        except Exception:
            daemon.kill()
    if sim and sim.poll() is None:
        sim.terminate()
        try:
            sim.wait(timeout=3)
        except Exception:
            sim.kill()
    shutil.rmtree(TMP, ignore_errors=True)
