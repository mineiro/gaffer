#!/usr/bin/env python3
"""Cross-platform live end-to-end integration test using gaffer-sim."""
import fcntl
import json
import os
import pty
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import termios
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


def studio_output(devices):
    """Check the GUI's output requests against both a subscriber and the lamps."""
    def call(stream, number, request):
        stream.write((json.dumps({"id": number, "req": request}) + "\n").encode())
        stream.flush()
        reply = json.loads(stream.readline())
        assert reply["id"] == number and reply["ok"], reply
        return reply["payload"]

    def expect(side, on, brightness):
        port = next(d["port"] for d in devices if side in d["name"])
        deadline = time.monotonic() + 3
        while True:
            lamp = http_req(port, "GET", "/elgato/lights")[1]["lights"][0]
            if bool(lamp["on"]) == on and lamp["brightness"] == brightness:
                return
            assert time.monotonic() < deadline, (side, lamp, on, brightness)
            time.sleep(0.03)

    with socket.socket(socket.AF_UNIX) as client, socket.socket(socket.AF_UNIX) as watch:
        for sock in (client, watch):
            sock.settimeout(4)
            sock.connect(SOCK)
        with client.makefile("rwb") as commands, watch.makefile("rwb") as events:
            initial = call(events, 1, "Subscribe")["Subscribed"]["desk"]
            assert initial["protocol_version"] >= 2
            left = next(l["id"] for l in initial["lights"] if "Left" in l["name"])
            steps = [
                ({"SetOutput": {"scale": 50, "solo": ""}}, 50, "", False),
                ({"SetOutput": {"scale": 50, "solo": left}}, 50, left, False),
                ({"SetBlackout": {"on": True}}, 50, left, True),
                ("Back", 50, left, False),
                ("Redo", 50, left, True),
                ({"SetBlackout": {"on": False}}, 50, left, False),
                ({"SetOutput": {"scale": 100, "solo": ""}}, 100, "", False),
            ]
            for number, (request, scale, solo, blackout) in enumerate(steps, 1):
                payload = call(commands, number, request)
                desk = payload["BackResult" if isinstance(request, str) else "Desk"]["desk"]
                while True:
                    seen = json.loads(events.readline())["Snapshot"]["desk"]
                    if seen["revision"] >= desk["revision"]:
                        break
                assert (seen["master_scale"], seen["solo_id"], seen["blackout"]) == (scale, solo, blackout)
                levels = {l["name"]: l["state"]["brightness"] for l in seen["lights"]}
                assert levels["Elgato Key Light Left"] == 55 and levels["Elgato Key Light Right"] == 30
                expect("Left", not blackout, 55 if blackout or scale == 100 else 28)
                expect("Right", not blackout and not solo, 30 if blackout or scale == 100 else 15)
                if blackout:
                    assert "Blackout" in cli("output").stdout
                    assert "Master 50%" in cli("list").stdout
                    group = json.loads(cli("watch", "--once", "--json").stdout)[-1]
                    assert group["blackout"] and group["soloId"] == left and group["masterScale"] == 50
            call(commands, 13, {"SetOutput": {"scale": 40, "solo": left}})
            call(commands, 14, {"SetBlackout": {"on": True}})
            assert cli("output", "reset").stdout.strip() == "Master 100%"
            expect("Left", True, 55)
            expect("Right", True, 30)
            name = "studio-online"
            call(commands, 8, {"SaveSceneOnline": {"name": name, "update": False}})
            call(commands, 9, {"SetBrightnessAlone": {"id": left, "brightness": 68}})
            expect("Left", True, 68)
            expect("Right", True, 30)
            call(commands, 10, {"ApplySceneOnline": {"name": name}})
            expect("Left", True, 55)
            call(commands, 11, {"SaveSceneOnline": {"name": name, "update": True}})
            call(commands, 12, {"DeleteScene": {"name": name}})


def compare_scenes(devices):
    """Drive the live TUI through a private PTY. No terminal graphics support required."""
    def snapshot():
        with socket.socket(socket.AF_UNIX) as sock:
            sock.settimeout(4)
            sock.connect(SOCK)
            sock.sendall(b'{"id":1,"req":{"GetDesk":{"include_hidden":true}}}\n')
            with sock.makefile("rb") as stream:
                desk = json.loads(stream.readline())["payload"]["Desk"]["desk"]
        intent = {lamp["id"]: lamp["state"] for lamp in desk["lights"]}
        output = (desk["master_scale"], desk["solo_id"], desk["blackout"])
        counts = []
        for device in devices:
            _, stats = http_req(device["port"], "GET", "/_sim/stats")
            counts.append((stats["writes"], stats["identifies"]))
        with open(CFG, "rb") as config:
            return intent, output, desk["links"], desk["scene_previews"], counts, config.read()

    def read_until(marker, count=1):
        data = bytearray()
        deadline = time.monotonic() + 5
        while data.count(marker) < count:
            remaining = deadline - time.monotonic()
            assert remaining > 0 and select.select([master], [], [], remaining)[0], (marker, data[-120:])
            chunk = os.read(master, 65536)
            assert chunk, (marker, data[-120:])
            data.extend(chunk)
        return bytes(data)

    cli("scene", "save", "test-look")
    before = snapshot()
    env = dict(os.environ, TERM="xterm-kitty", TERM_PROGRAM="kitty", COLORTERM="truecolor")
    for key in ("NO_COLOR", "OPENTUI_GRAPHICS", "TMUX", "STY", "ZELLIJ"):
        env.pop(key, None)
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 800, 480))
    proc = subprocess.Popen(
        [os.path.join(BIN, "gaffer-tui"), "--socket", SOCK],
        stdin=slave, stdout=slave, stderr=slave, env=env,
    )
    os.close(slave)
    try:
        first = read_until(b"\x1b[c")
        probe = re.search(rb"\x1b_Ga=q,i=(\d+),", first)
        assert probe and b"a=T," not in first
        os.write(master, b"\x1b_Gi=" + probe[1])
        os.write(master, b";OK\x1b\\\x1b[?62;c")
        assert b"a=T," in read_until(b"\x1b8")
        os.write(master, b"\x1b[200~BXi q\x1b[201~v")
        review = read_until(b"\x1b8", 2)
        assert b"READ ONLY" in review and b"Reported:" in review
        assert review.count(b"a=T,") == 2 and b"test-look" in review
        # Exercise the immediate recall key and other live controls in review.
        os.write(master, b"\x1bOP\r BXi[ul")
        other = read_until(b"\x1b8")
        assert b"studio-cam" in other and other.count(b"a=T,") == 1
        os.write(master, b"w.")
        wipe = read_until(b"\x1b8", 2)
        assert b"55% split" in wipe and wipe.count(b"a=p,") == 2 and b"a=T," not in wipe
        os.write(master, b"jk\x1b")
        assert b"DESK" in read_until(b"\x1b8")
        os.write(master, b"q")
        assert b"a=d,d=I," in read_until(b"\x1b[?1049l")
        assert proc.wait(timeout=4) == 0
    finally:
        os.close(master)
        if proc.poll() is None:
            proc.kill()
            proc.wait()
    assert before == snapshot(), "comparison changed desk, output, scenes, simulator counters or config"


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

    studio_output(devices)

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
    assert len(mcp_lines[1]["result"]["tools"]) == 23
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

    compare_scenes(devices)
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

    print("ALL 17 E2E CHECKS PASSED")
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
