#!/usr/bin/env python3
"""在远程 NAS 上通过 SSH 只读采集（ssh nas-host python3 - < nas_live.py）：
每块盘的容量、型号、所属阵列和卷、1 秒内的读写速度；卷的 df；CPU、内存、网络。输出 JSON。"""
import json, os, re, subprocess, time

SKIP = re.compile(r"^(loop|ram|zram|md|dm-|synoboot|nbd|isd|sr)")


def read(p, d=""):
    try:
        with open(p) as f:
            return f.read()
    except OSError:
        return d


def diskstats():
    out = {}
    for line in read("/proc/diskstats").splitlines():
        p = line.split()
        if len(p) >= 14:
            out[p[2]] = (int(p[5]), int(p[9]))  # 读、写扇区
    return out


def cpu():
    p = list(map(int, read("/proc/stat").splitlines()[0].split()[1:]))
    return sum(p), p[3] + p[4]


def net():
    rx = tx = 0
    for line in read("/proc/net/dev").splitlines()[2:]:
        name, rest = line.split(":", 1)
        name = name.strip()
        if name == "lo" or name.startswith(("docker", "veth", "br-", "ovs", "tun")):
            continue
        v = rest.split()
        rx += int(v[0]); tx += int(v[8])
    return rx, tx


def slaves(dev):
    """dm / md 设备一路往下找到物理盘。"""
    out = set()
    sd = f"/sys/class/block/{dev}/slaves"
    if not os.path.isdir(sd):
        base = re.sub(r"p?\d+$", "", dev) if not dev.startswith("nvme") else re.sub(r"p\d+$", "", dev)
        return {base}
    for s in os.listdir(sd):
        out |= slaves(s)
    return out


def md_level(dev):
    return read(f"/sys/block/{dev}/md/level").strip()


def find_md(dev):
    sd = f"/sys/class/block/{dev}/slaves"
    if dev.startswith("md"):
        return dev
    if os.path.isdir(sd):
        for s in os.listdir(sd):
            m = find_md(s)
            if m:
                return m
    return None


def main() -> None:
    d1, c1, n1, t1 = diskstats(), cpu(), net(), time.time()
    time.sleep(1)
    d2, c2, n2, t2 = diskstats(), cpu(), net(), time.time()
    dt = max(0.001, t2 - t1)

    disks = []
    block_names = sorted(os.listdir("/sys/block")) if os.path.isdir("/sys/block") else []
    for name in block_names:
        if SKIP.match(name):
            continue
        size = int(read(f"/sys/block/{name}/size", "0") or 0) * 512
        if size < 8e9:
            continue
        r = (d2.get(name, (0, 0))[0] - d1.get(name, (0, 0))[0]) * 512 / dt
        w = (d2.get(name, (0, 0))[1] - d1.get(name, (0, 0))[1]) * 512 / dt
        disks.append({"dev": name, "size": size, "model": read(f"/sys/block/{name}/device/model").strip(),
                      "ssd": read(f"/sys/block/{name}/queue/rotational").strip() == "0", "read": int(r), "write": int(w)})

    dm_map = {read(f"/sys/block/{d}/dm/name").strip(): d for d in block_names if d.startswith("dm-")}
    vols = []
    df = subprocess.run(["df", "-B1", "-P"], capture_output=True, text=True).stdout.splitlines()[1:]
    for line in df:
        p = line.split()
        if len(p) < 6:
            continue
        src, total, used, avail, mnt = p[0], int(p[1]), int(p[2]), int(p[3]), p[5]
        if not (re.match(r"^/(volume\d+|vol\d+)$", mnt) or mnt == "/"):
            continue
        dev = os.path.basename(os.path.realpath(src)) if src.startswith("/dev/") else ""
        dev = dm_map.get(dev, dev)
        phys = sorted(slaves(dev)) if dev else []
        md = find_md(dev) if dev else None
        vols.append({"mount": mnt, "total": total, "used": used, "avail": avail, "disks": phys,
                     "raid": md_level(md) if md else ("" if dev.startswith("nvme") or dev.startswith("sd") else ""), "md": md})

    mem = {k: int(v.split()[0]) * 1024 for k, v in (l.split(":", 1) for l in read("/proc/meminfo").splitlines() if ":" in l)}
    ct, ci = c2[0] - c1[0], c2[1] - c1[1]
    print(json.dumps({
        "time": int(t2), "disks": disks, "vols": vols,
        "cpu": round(100 * (1 - ci / ct), 1) if ct else None, "cores": os.cpu_count(),
        "mem_total": mem.get("MemTotal"), "mem_used": mem.get("MemTotal", 0) - mem.get("MemAvailable", 0),
        "net_rx": int((n2[0] - n1[0]) / dt), "net_tx": int((n2[1] - n1[1]) / dt),
        "load": read("/proc/loadavg").split()[:3], "uptime": int(float(read("/proc/uptime", "0").split()[0])),
    }))


if __name__ == "__main__":
    main()
