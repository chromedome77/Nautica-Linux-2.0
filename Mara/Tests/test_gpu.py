from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import gpu


class GPU(unittest.TestCase):
    def setUp(self):
        self.proc = self.enterContext(patch.object(gpu, "_PROC"))
        self.run = self.enterContext(patch.object(gpu.subprocess, "run"))
        self.run.return_value.stderr = b""
        self.row = b"NVIDIA GeForce RTX 5080, 16303, 14211, 3, 8\n"
        self.run.return_value.stdout = self.row
        self.processes(b"init")

    def processes(self, *names):
        entries = []
        for index, name in enumerate(names, 1):
            pid = MagicMock()
            pid.name = str(index)
            file = pid.__truediv__.return_value
            if isinstance(name, OSError):
                file.read_bytes.side_effect = name
            else:
                file.read_bytes.return_value = name + b"\n"
            entries.append(pid)
        self.proc.iterdir.return_value = entries
        return entries

    def test_fixed_fields_and_private_output(self):
        entries = self.processes(b"personal-title", b"init")
        self.assertEqual(gpu.sample(), dict(total=16303, free=14211, util=8,
                                            steam=False, busy=False, known=True))
        argv, = self.run.call_args.args
        self.assertEqual(tuple(argv), ("/usr/bin/nvidia-smi",
            "--query-gpu=name,memory.total,memory.free,utilization.gpu,utilization.memory",
            "--format=csv,noheader,nounits"))
        self.assertTrue(0 < self.run.call_args.kwargs["timeout"] <= 2)
        for pid in entries:
            pid.__truediv__.assert_called_once_with("comm")

    def test_steam_does_not_query_gpu_or_cache(self):
        for name in (b"steam", b"steamwebhelper", b"Steam"):
            self.processes(name)
            self.assertTrue(gpu.steam())
        self.processes(b"steam-monitor", b"othersteam", b"steamwebhelper ", b"blender")
        self.assertFalse(gpu.steam())
        self.run.assert_not_called()

    def test_independent_process_flags(self):
        self.processes(b"steamwebhelper", b"blender")
        reading = gpu.sample()
        self.assertTrue(reading["steam"] and reading["busy"] and reading["known"])
        self.processes(b"steam", b"blender-helper", b"obs.txt")
        reading = gpu.sample()
        self.assertTrue(reading["steam"])
        self.assertFalse(reading["busy"])
        self.processes(b"obs", FileNotFoundError(), ProcessLookupError())
        reading = gpu.sample()
        self.assertTrue(reading["known"] and reading["busy"])
        self.assertFalse(reading["steam"])

    def test_incomplete_process_list(self):
        for names in ((), (b"init", PermissionError())):
            self.processes(*names)
            self.assert_unknown()
            self.assertTrue(gpu.steam())
        self.proc.iterdir.side_effect = PermissionError()
        self.assert_unknown()

    def test_5080_selection_and_duplicate_rows(self):
        other = b"NVIDIA GeForce RTX 3080, 10240, 23, 99, 97\n"
        duplicate = b"NVIDIA GeForce RTX 5080, 16303, 14000, 19, 7\n"
        for rows in (other + self.row + duplicate, duplicate + self.row + other):
            self.run.return_value.stdout = rows
            self.assertEqual(gpu.sample(), dict(total=16303, free=14000, util=19,
                                                steam=False, busy=False, known=True))
        self.run.return_value.stdout = other + other.replace(b"3080", b"50800")
        self.assert_unknown()

    def assert_unknown(self):
        reading = gpu.sample()
        self.assertFalse(reading["known"])
        self.assertTrue(reading["busy"])

    def test_invalid_readings_are_busy(self):
        for output in (b"", b"Unknown", b"GPU, 0, 0, 0, 0", b"GPU, 10, 11, 0, 0",
                       b"GPU, 10, -1, 0, 0", b"GPU, 10, 9, 101, 0", b"GPU, 10, 9, 0, 101",
                       b"GPU, 10, 9, 0, N/A", b"GPU, 10, 9, 2", b"GPU, 10, 9, 0, 1, 2"):
            with self.subTest(output=output):
                self.run.return_value.stdout = output
                self.assert_unknown()
        self.run.return_value.stdout = self.row
        self.run.return_value.stderr = b"warning"
        self.assert_unknown()

    def test_unavailable_gpu_preserves_steam(self):
        self.processes(b"steam")
        for error in (FileNotFoundError(), subprocess.TimeoutExpired("smi", 2),
                      subprocess.CalledProcessError(1, "smi")):
            self.run.side_effect = error
            self.assertEqual(gpu.sample(), dict(total=0, free=0, util=0,
                                                steam=True, busy=True, known=False))
