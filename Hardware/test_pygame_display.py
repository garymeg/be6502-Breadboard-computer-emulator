import tempfile
import unittest
from collections import deque
from pathlib import Path

from Hardware.pygame_display import PygameHost


class DroppedFileTests(unittest.TestCase):
    def test_text_and_monitor_files_are_pasted_case_insensitively(self):
        with tempfile.TemporaryDirectory() as directory:
            for name in ("loader.txt", "loader.mon", "loader.MON"):
                with self.subTest(name=name):
                    path = Path(directory) / name
                    path.write_bytes(b"\xef\xbb\xbf: 0300 A9 00\r\nG 0300\n")
                    host = PygameHost.__new__(PygameHost)
                    host._paste_queue = deque()
                    host._rx_queue = deque()
                    host._paste_line_delay_s = 0.1

                    self.assertTrue(host._paste_text_file(str(path)))
                    self.assertEqual(bytes(host._rx_queue), b": 0300 A9 00\r")
                    self.assertEqual(bytes(host._paste_queue), b"G 0300\r")

    def test_other_file_types_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "loader.bin"
            path.write_bytes(b"G 0300\n")
            host = PygameHost.__new__(PygameHost)
            host._paste_queue = deque()
            self.assertFalse(host._paste_text_file(str(path)))
            self.assertFalse(host._paste_queue)


if __name__ == "__main__":
    unittest.main()
