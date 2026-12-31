"""mac-memory-textfile.sh reads vm_stat and sysctl right, and survives a failed extra.

The alert on dungeon depends on the swap counters, so an optional reading that fails
must not take them down with it.
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "mac-memory-textfile.sh"

VM_STAT = """Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                                6478.
Swapins:                                    100.
Swapouts:                                   250.
"""

PS = """  10     1 /Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/OrbStack Helper
  11     1 /Users/me/.local/share/claude/versions/2.1.299
  12     1 /Users/me/.local/share/claude/versions/2.1.299
  13     1 omlx-server
  14     1 /usr/sbin/bluetoothd
"""

TOP = """Processes: 5 total

PID    MEM   CMPRS
10     9741M 1024M
11     200M+ 50M-
12     1G    0B
13     21G   512M
14     512K  1M
"""

LAUNCHCTL = """PID\tStatus\tLabel
20\t0\torg.nixos.weather-bot
30\t-15\tcom.example.reporter
40\t0\tapplication.com.example.Editor.123.456
-\t0\torg.nixos.idle-job
60\t0\torg.nixos.worker alpha
70\t0\torg.nixos.worker beta
"""

NAMED_PS = """  20     1 /opt/venv/bin/python
  30     1 /opt/homebrew/Frameworks/Python.framework/Versions/3.11/Resources/Python.app/Contents/MacOS/Python
  31    30 /nix/store/abc-nodejs/bin/node
  32    20 -zsh
  33    20 /bin/bash
  34    20 /usr/sbin/helperd
  40     1 /usr/local/bin/python3.11
  41    40 /bin/sh
  50     1 /usr/local/bin/node
  60     1 /opt/venv/bin/python
  70     1 /opt/venv/bin/python
  71    20 /bin/dash
  72    20 /opt/venv/bin/python3.13t
  73    20 /usr/bin/ssh
"""

# A power of two each, so every sum is unambiguous.
NAMED_TOP = "PID MEM CMPRS\n" + "".join(
    f"{pid} {100 << i}M 0B\n" for i, pid in enumerate((20, 30, 31, 32, 33, 34, 40, 41, 50, 60, 70, 71, 72, 73))
)


def cat(text: str) -> str:
    return f"cat <<'X'\n{text}X"


def run(
    memory_pressure: str,
    top: str = cat(TOP),
    ps: str = cat(PS),
    launchctl: str = cat(LAUNCHCTL),
    python: str | None = "exit 1",
    log: str | None = None,
    grep: str | None = None,
    sysctl: str = "echo 2",
    step_timeout: str = "5",
) -> tuple[int, str]:
    with tempfile.TemporaryDirectory() as tmp:
        stubs = Path(tmp, "stubs")
        stubs.mkdir()
        if log is not None:
            path = Path(tmp, "Library/Logs/omlx.log")
            path.parent.mkdir(parents=True)
            path.write_text(log)
        bodies = {
            "vm_stat": cat(VM_STAT),
            "sysctl": sysctl,
            "memory_pressure": memory_pressure,
            "ps": ps,
            "top": top,
            "launchctl": launchctl,
            "python": python or "",
        }
        if grep is not None:
            bodies["grep"] = grep
        for name, body in bodies.items():
            (stubs / name).write_text(f"#!/bin/sh\n{body}\n")
            (stubs / name).chmod(0o755)
        out = Path(tmp, "out")
        env = {"PATH": f"{stubs}:{os.environ['PATH']}", "HOME": tmp, "NODE_EXPORTER_TEXTFILE_DIR": str(out)}
        env["MAC_MEMORY_STEP_TIMEOUT"] = step_timeout
        if python is not None:
            env["MAC_MEMORY_PYTHON"] = str(stubs / "python")
        rc = subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True, timeout=30).returncode
        prom = out / "memory.prom"
        leftovers = [p.name for p in out.iterdir() if p.name != "memory.prom"]
        return rc, (prom.read_text() if prom.exists() else "") + "".join(leftovers)


class TestMacMemoryTextfile(unittest.TestCase):
    def test_counters_are_pages_times_page_size(self):
        rc, prom = run('echo "System-wide memory free percentage: 37%"')
        self.assertEqual(rc, 0)
        self.assertIn("mac_memory_swapins_bytes_total 1638400", prom)
        self.assertIn("mac_memory_swapouts_bytes_total 4096000", prom)
        self.assertIn("mac_memory_pressure_level 2", prom)
        self.assertIn("mac_memory_free_percent 37", prom)

    def test_a_failed_memory_pressure_keeps_the_swap_counters(self):
        rc, prom = run("exit 1")
        self.assertEqual(rc, 0)
        self.assertIn("mac_memory_swapins_bytes_total 1638400", prom)
        self.assertNotIn("mac_memory_free_percent", prom)
        self.assertNotIn(".prom.", prom, "a temp file was left behind")

    def test_footprint_is_summed_per_app(self):
        rc, prom = run("exit 1")
        self.assertEqual(rc, 0)
        self.assertIn('mac_process_memory_bytes{app="OrbStack"} 10214178816', prom)
        self.assertIn('mac_process_memory_bytes{app="claude"} 1283457024', prom)
        self.assertIn('mac_process_memory_bytes{app="omlx-server"} 22548578304', prom)
        self.assertIn('mac_process_memory_bytes{app="other"} 524288', prom)

    def assertSwapCounters(self, rc: int, prom: str):
        self.assertEqual(rc, 0)
        self.assertIn("mac_memory_swapins_bytes_total 1638400", prom)
        self.assertIn("mac_memory_swapouts_bytes_total 4096000", prom)

    def test_a_failed_top_keeps_the_swap_counters(self):
        rc, prom = run("exit 1", top="exit 1")
        self.assertSwapCounters(rc, prom)

    def test_uncompressed_is_mem_minus_cmprs_and_never_negative(self):
        rc, prom = run("exit 1")
        self.assertEqual(rc, 0)
        self.assertIn('mac_process_uncompressed_bytes{app="OrbStack"} 9140436992\n', prom)
        self.assertIn('mac_process_uncompressed_bytes{app="claude"} 1231028224\n', prom)
        self.assertIn('mac_process_uncompressed_bytes{app="omlx-server"} 22011707392\n', prom)
        # 512K of MEM against 1M compressed.
        self.assertIn('mac_process_uncompressed_bytes{app="other"} 0\n', prom)

    def test_a_size_in_g_is_read_exactly(self):
        # Answers for the G pids it was asked about, and no others.
        rc, prom = run("exit 1", python='while read -r pid; do echo "$pid 2000000000$pid"; done')
        self.assertEqual(rc, 0)
        self.assertIn('mac_process_memory_bytes{app="omlx-server"} 200000000013\n', prom)
        self.assertIn('mac_process_uncompressed_bytes{app="omlx-server"} 199463129101\n', prom)
        self.assertIn('mac_process_memory_bytes{app="claude"} 200209715212\n', prom)
        self.assertIn('mac_process_memory_bytes{app="OrbStack"} 10214178816\n', prom)

    def test_a_failed_exact_read_keeps_tops_value(self):
        rc, prom = run("exit 1", python="exit 1")
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_memory_bytes{app="omlx-server"} 22548578304\n', prom)
        self.assertIn('mac_process_uncompressed_bytes{app="omlx-server"} 22011707392\n', prom)

    def test_interpreters_are_named_after_their_job_or_parents(self):
        rc, prom = run("exit 1", ps=cat(NAMED_PS), top=cat(NAMED_TOP))
        self.assertEqual(rc, 0)
        sizes = {
            "weather-bot": 100 + 800 + 1600 + 204800 + 409600,  # itself and its interpreters
            "com.example.reporter": 200 + 400,
            "helperd": 3200,  # only interpreters take a label
            "python3.11": 6400,  # application.* labels are ignored
            "sh": 12800,
            "node": 25600,
            "worker alpha": 51200,
            "worker beta": 102400,
            "ssh": 819200,
        }
        for app, mib in sizes.items():
            self.assertIn(f'mac_process_memory_bytes{{app="{app}"}} {mib << 20}\n', prom)
            self.assertIn(f'mac_process_uncompressed_bytes{{app="{app}"}} {mib << 20}\n', prom)

    def test_a_failed_launchctl_keeps_process_names(self):
        rc, prom = run("exit 1", ps=cat(NAMED_PS), top=cat(NAMED_TOP), launchctl="exit 1")
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_memory_bytes{app="python"}', prom)
        self.assertIn('mac_process_memory_bytes{app="node"}', prom)
        self.assertNotIn("weather-bot", prom)

    def test_a_failed_ps_keeps_the_swap_counters(self):
        rc, prom = run("exit 1", ps="exit 1")
        self.assertSwapCounters(rc, prom)
        self.assertNotIn("mac_process_", prom)

    def test_cmprs_in_g_is_subtracted_and_never_goes_negative(self):
        top = "PID MEM CMPRS\n13 21G 12G\n14 10G 11G\n"
        rc, prom = run("exit 1", top=cat(top))
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_uncompressed_bytes{app="omlx-server"} 9663676416\n', prom)
        self.assertIn('mac_process_uncompressed_bytes{app="bluetoothd"} 0\n', prom)

    def test_a_process_gone_before_the_exact_read_keeps_tops_value(self):
        # Answers for 12 only, as if 13 had exited.
        rc, prom = run("exit 1", python='echo "12 2000000000"')
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_memory_bytes{app="omlx-server"} 22548578304\n', prom)
        self.assertIn('mac_process_memory_bytes{app="claude"} 2209715200\n', prom)

    def test_a_failed_sysctl_keeps_the_swap_counters(self):
        rc, prom = run("exit 1", sysctl="exit 1")
        self.assertSwapCounters(rc, prom)
        self.assertNotIn("mac_memory_pressure_level", prom)

    def test_hung_steps_keep_the_swap_counters(self):
        hang = "exec sleep 60"
        rc, prom = run(
            hang, top=hang, ps=hang, launchctl=hang, python=hang, grep=hang, sysctl=hang, log="x\n", step_timeout="1"
        )
        self.assertSwapCounters(rc, prom)

    def test_output_cut_off_by_the_time_limit_is_discarded(self):
        for step, rows in (("top", TOP), ("ps", PS)):
            part = "".join(rows.splitlines(keepends=True)[:4])
            rc, prom = run("exit 1", step_timeout="1", **{step: f"{cat(part)}\nexec sleep 60"})
            self.assertSwapCounters(rc, prom)
            self.assertNotIn("mac_process_", prom, step)

    def test_an_uncountable_log_keeps_the_swap_counters(self):
        rc, prom = run("exit 1", log="x\n", grep="exit 2")
        self.assertSwapCounters(rc, prom)
        self.assertNotIn("omlx_prefill_throttled_total", prom)

    def test_a_process_that_exits_after_top_still_counts(self):
        ps = f'[ -e "$HOME/gone" ] || {cat(PS)}'
        rc, prom = run("exit 1", ps=ps, top=f'touch "$HOME/gone"\n{cat(TOP)}')
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_memory_bytes{app="omlx-server"} 22548578304\n', prom)

    @unittest.skipUnless(sys.platform == "darwin", "needs libproc")
    def test_libproc_reads_a_real_footprint(self):
        pid = os.getpid()
        rc, prom = run(
            "exit 1",
            ps=f"echo '{pid} 1 probe'",
            top=f"echo '{pid} 1G 0B'",
            python=None,
        )
        self.assertEqual(rc, 0)
        line = next(x for x in prom.splitlines() if x.startswith("mac_process_memory_bytes{"))
        app, value = line.split()
        self.assertNotEqual(int(value), 1 << 30)
        self.assertTrue(1 << 20 < int(value) < 1 << 30, line)

    @unittest.skipUnless(sys.platform == "darwin", "needs libproc")
    def test_libproc_failing_on_a_missing_pid_keeps_tops_value(self):
        rc, prom = run("exit 1", ps="echo '999999 1 gone'", top="echo '999999 1G 0B'", python=None)
        self.assertSwapCounters(rc, prom)
        self.assertIn('mac_process_memory_bytes{app="gone"} 1073741824\n', prom)


if __name__ == "__main__":
    unittest.main()
