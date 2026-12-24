import unittest

from ui_test_startup import stuck_launch


LAUNCH = """Test Case 'catalog' started (Iteration 1 of 2).
    t =     0.03s Start Test at 2026-12-24 21:06:01
    t =     1.78s Set Up
    t =     1.89s Open com.lorvex.apple
    t =     1.89s     Launch com.lorvex.apple
"""
RETRY = LAUNCH.replace("1 of 2", "2 of 2")
TIMEOUT = """<unknown>:0: error: Failed to launch app via Xcode: Timed out while launching application via Xcode.
    t =    68.24s Tear Down
Test Case 'catalog' failed (68.972 seconds).
"""


class StartupTests(unittest.TestCase):
    def test_only_the_initial_timeout_and_stalled_retry_qualify(self):
        self.assertTrue(stuck_launch(LAUNCH + TIMEOUT + RETRY))
        self.assertFalse(stuck_launch(LAUNCH + TIMEOUT))
        self.assertFalse(stuck_launch(LAUNCH + TIMEOUT + RETRY.replace("catalog", "another")))
        self.assertFalse(stuck_launch(LAUNCH + TIMEOUT + RETRY + TIMEOUT))

    def test_a_real_test_failure_or_any_interaction_stays_red(self):
        self.assertFalse(stuck_launch(LAUNCH + "error: assertion failed\n" + RETRY))
        interaction = "    t =  1.96s Tap on Add\n"
        self.assertFalse(stuck_launch(LAUNCH + interaction + TIMEOUT + RETRY))
        self.assertFalse(stuck_launch(LAUNCH + TIMEOUT + RETRY + interaction))
        self.assertFalse(stuck_launch("Test Case 'previous' started.\n" + LAUNCH + TIMEOUT + RETRY))
