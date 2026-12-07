import errno
import io
import os
from contextlib import redirect_stdout
from pathlib import Path
import stat
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from scripts import write_image


class WriteImageTests(unittest.TestCase):
    disk_path = "/dev/test-card"
    contents = b"installer test bytes\n"
    expected_number = "8:16"
    expected_sequence = 42

    def setUp(self):
        work = self.enterContext(tempfile.TemporaryDirectory())
        self.image = Path(work, "sd.img")
        self.image.write_bytes(self.contents)
        self.target = os.memfd_create("installer-card-test")
        self.addCleanup(os.close, self.target)
        self.disk_sequence = self.expected_sequence
        self.open_disk = self.enterContext(patch.object(write_image.os, "open"))
        self.open_disk.side_effect = lambda *_: os.dup(self.target)
        self.enterContext(patch.object(write_image.os, "fstat", return_value=SimpleNamespace(
            st_mode=stat.S_IFBLK, st_rdev=os.makedev(8, 16),
        )))
        self.ioctl = self.enterContext(patch.object(write_image.fcntl, "ioctl", side_effect=self.disk_ioctl))
        self.real_run = subprocess.run
        self.run_command = self.enterContext(patch.object(write_image.subprocess, "run", side_effect=self.run_quietly))
        self.enterContext(redirect_stdout(io.StringIO()))

    def disk_ioctl(self, _descriptor, request, data=None):
        if request == write_image.BLKGETDISKSEQ:
            data[0] = self.disk_sequence

    def run_quietly(self, command, **kwargs):
        kwargs.setdefault("stdout", subprocess.PIPE)
        return self.real_run(command, stderr=subprocess.PIPE, **kwargs)

    def flash(self):
        write_image.write_image(
            self.disk_path, self.expected_number, self.expected_sequence,
            str(self.image), len(self.contents),
        )

    def test_reused_device_number_is_rejected_before_write(self):
        self.disk_sequence += 1
        with self.assertRaisesRegex(OSError, "Disk identity changed"):
            self.flash()
        self.run_command.assert_not_called()

    def test_busy_disk_is_rejected_before_write(self):
        self.open_disk.side_effect = OSError(errno.EBUSY, "Device or resource busy")
        with self.assertRaises(OSError) as error:
            self.flash()
        self.assertEqual(error.exception.errno, errno.EBUSY)
        self.run_command.assert_not_called()

    def test_unavailable_disk_sequence_is_rejected_before_write(self):
        self.ioctl.side_effect = OSError(errno.ENOTTY, "Inappropriate ioctl for device")
        with self.assertRaisesRegex(OSError, "Cannot read Linux disk sequence"):
            self.flash()
        self.run_command.assert_not_called()

    def test_write_compare_and_refresh_use_the_same_open_disk(self):
        self.flash()

        self.open_disk.assert_called_once_with(self.disk_path, os.O_RDWR | os.O_EXCL | os.O_NOFOLLOW)
        write_call, compare_call = self.run_command.call_args_list
        descriptor = write_call.kwargs["stdout"]
        self.assertEqual(compare_call.kwargs["stdin"], descriptor)
        self.ioctl.assert_called_with(descriptor, write_image.BLKRRPART)
        self.assertEqual(os.pread(self.target, len(self.contents), 0), self.contents)

    def test_readback_mismatch_exits_with_an_error(self):
        def corrupt_before_comparison(command, **kwargs):
            if command[0] == "cmp":
                os.pwrite(self.target, b"X", 0)
            return self.run_quietly(command, **kwargs)

        self.run_command.side_effect = corrupt_before_comparison
        argv = [
            "write_image.py", self.disk_path, self.expected_number, str(self.expected_sequence),
            str(self.image), str(len(self.contents)),
        ]
        with patch.object(write_image.sys, "argv", argv):
            with self.assertRaisesRegex(SystemExit, "Read-back comparison failed"):
                write_image.main()
        self.assertEqual(self.ioctl.call_count, 1)
