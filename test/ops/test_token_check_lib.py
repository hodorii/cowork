import datetime
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import token_check_lib as lib  # noqa: E402


class JudgeAgentTest(unittest.TestCase):
    def judge(self, tokens, status="idle", idle=10, user="작업", typed=False):
        return lib.judge_agent(tokens, status, idle, user, typed)

    def test_300k_boundary(self):
        self.assertIsNone(self.judge(300_000))
        self.assertEqual(self.judge(300_001), lib.ACTION_HANDOVER)

    def test_working_over_300k_is_handover(self):
        self.assertEqual(self.judge(400_000, status="working", idle=500), lib.ACTION_HANDOVER)

    def test_60_minute_boundary_for_recent(self):
        self.assertEqual(self.judge(350_000, idle=60), lib.ACTION_HANDOVER)
        self.assertIsNone(self.judge(350_000, idle=61))

    def test_between_150k_and_300k_is_kept(self):
        self.assertIsNone(self.judge(200_000, status="working"))

    def test_blocked_waiting_excluded(self):
        self.assertIsNone(self.judge(400_000, status="blocked"))
        self.assertIsNone(self.judge(400_000, status="waiting"))

    def test_broadcast_reply_excluded(self):
        self.assertIsNone(self.judge(400_000, user="방송: 토큰 점검"))
        self.assertIsNone(self.judge(400_000, user="토큰 점검(자동): 문맥 300k"))

    def test_typed_input_excluded(self):
        self.assertIsNone(self.judge(400_000, typed=True))

    def test_unknown_context_excluded(self):
        self.assertIsNone(self.judge(None))


class FreshSessionTest(unittest.TestCase):
    def test_150k_and_61_minutes(self):
        self.assertTrue(lib.needs_fresh_session(150_000, "idle", 61))
        self.assertFalse(lib.needs_fresh_session(149_999, "idle", 61))
        self.assertFalse(lib.needs_fresh_session(150_000, "idle", 60))
        self.assertFalse(lib.needs_fresh_session(500_000, "working", 500))

    def test_resting_lead_is_not_prompted(self):
        self.assertIsNone(lib.judge_agent(200_000, "idle", 120, "작업", False))


class PmJudgeTest(unittest.TestCase):
    def test_pm_cases(self):
        self.assertEqual(lib.judge_alert_agent(301_000, "working", 0), lib.ACTION_HANDOVER)
        self.assertEqual(lib.judge_alert_agent(160_000, "idle", 90), lib.ACTION_FRESH_SESSION)
        self.assertIsNone(lib.judge_alert_agent(160_000, "working", 0))


class TypedInputTest(unittest.TestCase):
    def test_dim_text_is_autocomplete(self):
        self.assertFalse(lib.has_real_typed_input("❯\xa0\x1b[0m\x1b[2m방송: 자동완성\x1b[0m\r"))

    def test_plain_text_is_real_input(self):
        self.assertTrue(lib.has_real_typed_input("❯ \x1b[0m\x1b[38;2;255;255;255m사용자 입력\x1b[0m"))

    def test_empty_prompt(self):
        self.assertFalse(lib.has_real_typed_input("❯ \x1b[0m   \x1b[0m"))

    def test_last_prompt_line_wins(self):
        text = "❯ \x1b[0m이전 입력 에코\n상태줄\n❯\xa0\x1b[0m\x1b[2m자동완성\x1b[0m"
        self.assertFalse(lib.has_real_typed_input(text))

    def test_no_prompt_line(self):
        self.assertFalse(lib.has_real_typed_input("출력만 있음"))


class MemoryTest(unittest.TestCase):
    GIB = 1024**3

    def test_available_boundary(self):
        self.assertTrue(lib.is_memory_low(2 * self.GIB - 1, 8 * self.GIB, 0))
        self.assertFalse(lib.is_memory_low(2 * self.GIB, 8 * self.GIB, 0))

    def test_swap_boundary(self):
        self.assertTrue(lib.is_memory_low(8 * self.GIB, 100, 90))
        self.assertFalse(lib.is_memory_low(8 * self.GIB, 100, 89))

    def test_no_swap(self):
        self.assertFalse(lib.is_memory_low(8 * self.GIB, 0, 0))


class MinutesTest(unittest.TestCase):
    def test_minutes_between(self):
        now = datetime.datetime(2026, 12, 11, 6, 0, tzinfo=datetime.timezone.utc)
        self.assertEqual(lib.minutes_between("2026-12-11T05:00:00.000Z", now), 60)
        self.assertIsNone(lib.minutes_between(None, now))


class PerAgentHandoverTest(unittest.TestCase):
    def test_lower_threshold_for_one_agent_only(self):
        self.assertEqual(lib.judge_agent(120_000, "idle", 5, "작업", False, 100_000), lib.ACTION_HANDOVER)
        self.assertIsNone(lib.judge_agent(120_000, "idle", 5, "작업", False))


if __name__ == "__main__":
    unittest.main()
