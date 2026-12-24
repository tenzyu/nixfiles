"""Exercise process accounting without reading a live session."""
import os
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

module = runpy.run_path(str(Path(__file__).with_name("memory-snapshot.py")))
process_pss = module["process_pss"]
group_activity = module["group_activity"]
collect_wakeups = module["collect_wakeups"]
generation_path = module["generation_path"]
group_memory = module["group_memory"]
task_stat = module["task_stat"]
scheduler_sample = module["scheduler_sample"]
schedstat_wakeups = module["schedstat_wakeups"]
memory_totals = module["memory_totals"]
unit_inventory = module["unit_inventory"]
jay_inventory = module["jay_inventory"]
user_manager = module["user_manager"]


class ProcessAccounting(unittest.TestCase):
    def test_unreadable_and_non_utf8_processes(self):
        with tempfile.TemporaryDirectory() as root:
            proc = Path(root)
            for pid in ("1", "2", "3", "4"):
                (proc / pid).mkdir()
            (proc / "1/smaps_rollup").write_text("Pss: 20 kB\nPss_Anon: 5 kB\n")
            (proc / "1/comm").write_bytes(b"game-\xff\n")
            (proc / "2/smaps_rollup").write_text("Rss: 10 kB\n")
            (proc / "3/smaps_rollup").write_text("Pss: 3 kB\n")
            self.assertEqual(process_pss(proc), ([{"pid": 1, "comm": "game-\ufffd", "pss_kib": 20,
                                                   "pss_anon_kib": 5}], 3))

    def test_detailed_process_and_cgroup_totals(self):
        with tempfile.TemporaryDirectory() as root:
            proc = Path(root)
            pid = proc / "2"
            pid.mkdir()
            (pid / "comm").write_text("fixture\n")
            (pid / "smaps_rollup").write_text(
                "Pss: 20 kB\nPss_Anon: 12 kB\nRss: 25 kB\n"
                "Private_Clean: 3 kB\nPrivate_Dirty: 8 kB\n"
                "Private_Hugetlb: 2 kB\nSwapPss: 4 kB\n")
            (pid / "cgroup").write_text("0::/test.service\n")
            (pid / "status").write_text("Threads:\t3\n")
            rows, unavailable = process_pss(proc, detailed=True)
            self.assertEqual(unavailable, 0)
            self.assertEqual(rows[0]["uss_kib"], 13)
            self.assertEqual(group_memory(rows)["/test.service"], {
                "processes": 1, "pss_kib": 20, "uss_kib": 13, "rss_kib": 25,
                "pss_anon_kib": 12, "swap_pss_kib": 4, "threads": 3})

    def test_thread_identity_and_cgroup_deltas(self):
        def task(cg, cpu, v, n):
            return {"cgroup": cg, "cpu_ticks": cpu,
                    "voluntary_ctxt_switches": v, "nonvoluntary_ctxt_switches": n}
        def sample(ns, tasks, ctxt, cpu, sched, cgroup):
            return {"started_ns": ns, "finished_ns": ns, "tasks": tasks,
                    "unavailable": 0, "system_ctxt": ctxt, "system_cpu_ticks": cpu,
                    "pressure": {}, "schedstat": sched, "cgroup_cpu": cgroup}
        before = sample(1_000_000_000, {(1, 1): task("/a", 4, 1, 1),
                         (2, 1): task("/a", 10, 4, 2), (3, 1): task("/a", 1, 1, 1)},
                         20, [0]*8, {"cpu0": 5},
                         {"/a": {"inode": 1, "counters": {"usage_usec": 10}},
                          "/b": {"inode": 2, "counters": {"usage_usec": 40}}})
        after = sample(3_000_000_000, {(1, 1): task("/a", 14, 7, 3),
                        (2, 2): task("/a", 2, 1, 1), (3, 1): task("/b", 2, 2, 2)},
                        40, [1]*8, {"cpu0": 9},
                        {"/a": {"inode": 1, "counters": {"usage_usec": 20}},
                         "/b": {"inode": 2, "counters": {"usage_usec": 70}}})
        delta = group_activity(before, after, 100)
        self.assertEqual(delta["matched_threads"], 1)
        self.assertEqual(delta["new_threads"], 1)
        self.assertEqual(delta["exited_threads"], 1)
        self.assertEqual(delta["migrated_threads"], 1)
        self.assertEqual(delta["matched_thread_cgroups"]["/a"]["cpu_seconds"], .1)
        self.assertEqual(delta["matched_thread_cgroups"]["/a"]["context_switches_per_second"], 4)
        self.assertEqual(delta["matched_thread_context_switches"], 8)
        self.assertEqual(delta["system_context_switches"], 20)
        self.assertEqual(delta["system_cpu_tick_hz"], 100)
        self.assertEqual(set(delta["matched_thread_cgroups"]), {"/a"})
        self.assertEqual(delta["nonroot_cgroup_cpu_stat_delta"], {
            "/a": {"usage_usec": 10}, "/b": {"usage_usec": 30},
        })
        self.assertEqual(delta["schedstat_try_to_wake_up_delta"], 4)

    def test_root_cpu_accounting_never_enters_nonroot_deltas(self):
        def sample(value, inode=1):
            return {"cgroup_cpu": {
                "/": {"inode": 1, "counters": {"usage_usec": value}},
                "/app": {"inode": 2, "counters": {"usage_usec": value * 2}},
                "/recreated": {"inode": inode, "counters": {"usage_usec": value}},
            }}
        self.assertEqual(module["cgroup_cpu_delta"](sample(10), sample(20, 3)),
                         {"/app": {"usage_usec": 20}})

    def test_requested_wakeup_measurement_requires_complete_tracepoint_counts(self):
        valid = "0,,sched:sched_wakeup,1000000,100.00,\n42,,sched:sched_wakeup_new,1000000,100.00,\n"
        with tempfile.TemporaryDirectory() as root:
            perf = Path(root, "perf")
            perf.write_text(f"#!{sys.executable}\nimport sys\n"
                            "if not {'-a', '--no-scale'}.issubset(sys.argv): sys.exit(1)\n"
                            f"print({valid!r})\n")
            perf.chmod(0o700)
            measured = collect_wakeups(str(perf), 2)
            self.assertEqual(measured["counts"], {"sched:sched_wakeup": 0, "sched:sched_wakeup_new": 42})
            self.assertEqual(measured["requested_seconds"], 2)
            self.assertEqual(measured["scope"], "system-wide")
        with self.assertRaisesRegex(ValueError, "absolute path"):
            collect_wakeups("perf", 2)
        for output in (valid.splitlines()[0], valid.replace("42", "<not counted>"),
                       valid.replace("100.00", "50.00"), valid + valid):
            with patch.dict(collect_wakeups.__globals__, {"command_output":
                    lambda *args, **kwargs: {"exit_code": 0, "stdout": output}}):
                with self.assertRaises(ValueError):
                    collect_wakeups("/fixture/perf", 2)
        for failure in ({"error": "missing"}, {"exit_code": 1, "stderr": "permission denied"}):
            with patch.dict(collect_wakeups.__globals__, {"command_output":
                    lambda *args, **kwargs: failure}):
                with self.assertRaisesRegex(ValueError, "perf failed"):
                    collect_wakeups("/fixture/perf", 2)

    def test_missing_generation_is_not_a_real_store_path(self):
        with tempfile.TemporaryDirectory() as root:
            link = Path(root, "current")
            self.assertIsNone(generation_path(link))
            target = Path(root, "system")
            link.symlink_to(target)
            self.assertIsNone(generation_path(link))
            target.mkdir()
            self.assertEqual(generation_path(link), str(target))

    def test_proc_stat_comm_and_schedstat(self):
        fields = ["S"] + ["0"]*19
        fields[11], fields[12], fields[19] = "4", "6", "123"
        self.assertEqual(task_stat("1 (name ) with spaces) " + " ".join(fields)), (123, 10))
        with tempfile.TemporaryDirectory() as root:
            proc = Path(root)
            (proc / "sys/kernel").mkdir(parents=True)
            (proc / "sys/kernel/sched_schedstats").write_text("0")
            (proc / "schedstat").write_text("version 17\ncpu0 0 0 0 0 99 0 0 0 0\n")
            self.assertIsNone(schedstat_wakeups(proc))
            (proc / "sys/kernel/sched_schedstats").write_text("1")
            self.assertEqual(schedstat_wakeups(proc), {"cpu0": 99})

    def test_missing_metrics_not_zero(self):
        self.assertIsNone(memory_totals([{"pss_kib": 2}])["swap_pss_kib"])
        self.assertEqual(memory_totals([{"pss_kib": 2}])["pss_kib"], 2)

    def test_unit_inventory_includes_activators_and_reports_failure(self):
        output = [{"exit_code": 0, "stdout": "a.service loaded active running\nb.socket loaded active listening\nc.timer loaded active waiting\n"},
                  {"exit_code": 0, "stdout": "Id=a.service\nTriggeredBy=b.socket\n\nId=b.socket\nTriggers=a.service\n\nId=c.timer\n"}]
        with patch.dict(unit_inventory.__globals__, {"command_output": lambda args: output.pop(0)}):
            self.assertEqual(unit_inventory(["systemctl"])["units"][0]["TriggeredBy"], "b.socket")
        with patch.dict(unit_inventory.__globals__, {"command_output": lambda args: {"error": "no bus"}}):
            self.assertEqual(unit_inventory(["systemctl"]), {"error": "no bus"})

    def test_jay_jsonl_and_read_only_queries(self):
        calls = []
        def run(args, timeout=15):
            calls.append(args)
            return {"exit_code": 0, "stdout": '{"test":1}\n{"test":2}\n', "stderr": ""}
        with patch.dict(jay_inventory.__globals__, {"command_output": run}), patch("os.geteuid", return_value=1000):
            result = jay_inventory("/nix/store/test/bin/jay", "wayland-1")
            self.assertEqual(result["queries"]["graphics"]["records"], [{"test": 1}, {"test": 2}])
            self.assertEqual(set(result["queries"]), {
                "version", "pid", "graphics", "input", "idle", "xwayland", "color_management",
            })
            self.assertTrue(all("WAYLAND_DISPLAY=wayland-1" in cmd and "--json" in cmd for cmd in calls))
            self.assertFalse(any("trace" in cmd or "clients" in cmd or "tree" in cmd for cmd in calls))
            self.assertIn("unavailable", jay_inventory("/bin/jay", "../other"))
        with patch("os.geteuid", return_value=0), patch.dict("os.environ", {"SUDO_UID": "0"}):
            self.assertIn("unavailable", jay_inventory("/bin/jay", "wayland-1"))

    def test_root_session_queries_share_nonroot_identity_boundary(self):
        user = SimpleNamespace(pw_name="desktop", pw_dir="/home/desktop")
        with patch("os.geteuid", return_value=0), patch("pwd.getpwuid", return_value=user):
            for invalid in ("0", "00", "", "not-a-uid"):
                with patch.dict("os.environ", {"SUDO_UID": invalid}), patch.dict(
                        user_manager.__globals__, {"unit_inventory": lambda _: self.fail("root query attempted")}):
                    self.assertIn("error", user_manager())
                    self.assertIn("unavailable", jay_inventory("/bin/jay", "wayland-1"))
            with patch.dict("os.environ", {"SUDO_UID": "1000"}), patch.dict(
                    user_manager.__globals__, {"unit_inventory": lambda argv: argv}):
                prefix = user_manager()
                self.assertEqual(prefix[:6], ["runuser", "-u", "desktop", "--", "env", "-i"])
                self.assertIn("XDG_RUNTIME_DIR=/run/user/1000", prefix)
                self.assertIn("DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus", prefix)
                self.assertEqual(prefix[-2:], ["systemctl", "--user"])

    def test_jay_missing_socket_stops_queries(self):
        calls = []
        def run(args, timeout=15):
            calls.append(args)
            return {"exit_code": 1, "stdout": "", "stderr": "no socket"}
        with patch.dict(jay_inventory.__globals__, {"command_output": run}), patch("os.geteuid", return_value=1000):
            self.assertEqual(list(jay_inventory("/bin/jay", "wayland-1")["queries"]), ["version", "pid"])
            self.assertEqual(len(calls), 2)

    def test_directory_identity_survives_path_replacement(self):
        with tempfile.TemporaryDirectory() as root:
            proc = Path(root) / "proc"
            proc.mkdir()
            pid = proc / "1"
            pid.mkdir()
            (pid / "smaps_rollup").write_text("Pss: 20 kB\n")
            (pid / "comm").write_text("original\n")
            original_open = os.open
            original_read = Path.read_text

            def replace():
                pid.rename(Path(root) / "old")
                pid.mkdir()
                (pid / "comm").write_text("replacement\n")

            def open_before_comm(path, *args, **kwargs):
                if path == "comm":
                    replace()
                return original_open(path, *args, **kwargs)

            def read_before_comm(path, *args, **kwargs):
                if path == pid / "comm":
                    replace()
                return original_read(path, *args, **kwargs)

            with patch.object(os, "open", side_effect=open_before_comm), \
                    patch.object(Path, "read_text", new=read_before_comm):
                rows, unavailable = process_pss(proc)
            self.assertEqual(rows, [{"pid": 1, "comm": "original", "pss_kib": 20}])
            self.assertEqual(unavailable, 0)


if __name__ == "__main__":
    unittest.main()
