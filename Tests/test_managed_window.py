import unittest
from SDK.phk import managed_window

class WindowProtocol(unittest.TestCase):
    def test_legacy(self):
        self.assertIsNone(managed_window({}))

    def test_accessory(self):
        self.assertEqual(managed_window(dict(NiMaManagedWindow="1", LSUIElement=True)), "1")

    def test_invalid(self):
        for version, agent, background in [("2", True, False), ("1", 1, False), ("1", False, False), ("1", True, True), (1, True, False)]:
            with self.assertRaises(ValueError):
                managed_window(dict(NiMaManagedWindow=version, LSUIElement=agent, LSBackgroundOnly=background))
