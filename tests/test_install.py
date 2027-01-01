"""Installer checks in a throwaway home folder.  Run: python3 -m unittest discover tests"""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "install.py"
STOCK = "qrc:/qml/QGroundControl/FlightMap/Widgets/VerticalCompassAttitude.qml"
BASE = '[General]\nSettingsVersion=9\nx="a=b;c"\n'
VIDEO = "\n[Video]\nvideoSource=UDP h.265 Video Stream\n"


class InstallTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.ini = self.home / ".config/QGroundControl/QGroundControl.ini"
        self.launcher = self.home / ".local/share/applications/qgroundcontrol.desktop"
        self.data = self.home / ".local/share/qgc-mods"
        for path in (self.ini, self.launcher):
            path.parent.mkdir(parents=True)
        # Stand-in for pgrep, so the tests also pass while QGroundControl is open
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.fake_pgrep(1)
        self.launcher.write_text("[Desktop Entry]\nName=QGroundControl\nExec=/opt/QGC.AppImage\nTerminal=false\n")

    def fake_pgrep(self, code):
        (self.bin / "pgrep").write_text(f"#!/bin/sh\nexit {code}\n")
        (self.bin / "pgrep").chmod(0o755)

    def run_script(self, *args):
        env = {**os.environ, "HOME": str(self.home), "PATH": f"{self.bin}:{os.environ['PATH']}"}
        return subprocess.run([sys.executable, str(SCRIPT), *args], env=env, capture_output=True, text=True)

    def round_trip(self, ini):
        self.ini.write_text(ini)
        launcher = self.launcher.read_text()
        for _ in range(2):      # installing twice must be harmless
            result = self.run_script()
            self.assertEqual(result.returncode, 0, result.stderr)
        text = self.ini.read_text()
        self.assertEqual(text.count("instrumentQmlFile2="), 1)
        self.assertIn((self.data / "FlightDisplay.qml").as_uri(), text)
        self.assertTrue((self.data / "fonts/OpenSans-Bold.ttf").exists())
        self.assertIn("Exec=env QT_ENABLE_HIGHDPI_SCALING=0 /opt/QGC.AppImage", self.launcher.read_text())
        self.assertEqual(self.run_script("--undo").returncode, 0)
        self.assertEqual(self.launcher.read_text(), launcher)
        self.assertFalse((self.data / "FlightDisplay.qml").exists())
        return self.ini.read_text()

    def test_group_exists(self):
        ini = BASE + "\n[FlyView]\nother=1\n" + VIDEO
        self.assertEqual(self.round_trip(ini), ini)

    def test_previous_panel_comes_back(self):
        ini = BASE + f"\n[FlyView]\nother=1\ninstrumentQmlFile2={STOCK}\n" + VIDEO
        self.assertEqual(self.round_trip(ini), ini)

    def test_no_group(self):
        after = self.round_trip(BASE + VIDEO)
        self.assertNotIn("instrumentQmlFile2", after)
        self.assertTrue(after.startswith(BASE + VIDEO))

    def test_undo_keeps_a_panel_chosen_later(self):
        self.ini.write_text(BASE)
        self.run_script()
        self.ini.write_text(BASE + f"\n[FlyView]\ninstrumentQmlFile2={STOCK}\n")
        self.run_script("--undo")
        self.assertIn(STOCK, self.ini.read_text())

    def test_stops_while_qgc_runs(self):
        self.ini.write_text(BASE)
        self.fake_pgrep(0)
        self.assertNotEqual(self.run_script().returncode, 0)
        self.assertEqual(self.ini.read_text(), BASE)

    def test_stops_without_settings(self):
        self.assertNotEqual(self.run_script().returncode, 0)
        self.assertFalse(self.data.exists())


if __name__ == "__main__":
    unittest.main()
