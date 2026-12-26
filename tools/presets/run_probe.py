#!/usr/bin/env python3
"""预设：运行 Godot 探针，读到完成标记即收尾，不被引擎退出阶段的清理挂起拖住。

通过环境变量传入：PF_MARKER（完成标记）、PF_LABEL（名称）、PF_TIMEOUT_S（超时秒）。
用法: tools/presets/run_probe.py <godot 命令...>
"""
import os
import queue
import re
import subprocess
import sys
import threading
import time

NOISE = re.compile(
    r"ObjectDB|resources still in use|V-Sync|Resumed function|Attempting to make child"
)
BAD = re.compile(r"SCRIPT ERROR|Parse Error")


def main() -> int:
    marker = os.environ.get("PF_MARKER", "")
    label = os.environ.get("PF_LABEL", "probe")
    timeout = float(os.environ.get("PF_TIMEOUT_S", "120"))
    cmd = sys.argv[1:]
    if not cmd:
        sys.exit("缺少 Godot 命令")

    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, errors="replace", bufsize=1)
    lines: queue.Queue = queue.Queue()

    def reader() -> None:
        for line in proc.stdout:
            lines.put(line)
        lines.put(None)

    threading.Thread(target=reader, daemon=True).start()

    done_at = None
    bad = False
    deadline = time.monotonic() + timeout
    while True:
        remain = deadline - time.monotonic()
        if remain <= 0:
            break
        try:
            line = lines.get(timeout=min(0.2, remain))
        except queue.Empty:
            continue
        if line is None:
            break
        if not NOISE.search(line):
            sys.stdout.write(line)
            sys.stdout.flush()
        if BAD.search(line):
            bad = True
        if marker and marker in line and done_at is None:
            done_at = time.monotonic()
        if done_at is not None and time.monotonic() - done_at >= 2.0:
            break

    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=2)
    rc = proc.returncode
    if bad or (marker and done_at is None):
        print("[pf] %s 失败（rc=%s：存在脚本错误或未跑完）" % (label, rc), file=sys.stderr)
        return 1
    if rc not in (0, -15, -9, 124, 134):
        print("[pf] %s 失败（rc=%s）" % (label, rc), file=sys.stderr)
        return 1
    if rc != 0:
        print("[pf] %s 完成（Godot 退出阶段 rc=%s，已按完成标记判定通过）" % (label, rc))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
