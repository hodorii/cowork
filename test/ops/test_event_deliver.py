import datetime
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import event_deliver as deliver  # noqa: E402

NOW = datetime.datetime(2026, 12, 11, 15, 0, 0)
IDLE = {"name": "pm", "pane_id": "w:p1", "agent_status": "idle"}


class SpoolTest(unittest.TestCase):
    def test_merge_skips_pending_and_delivered_duplicates(self):
        spool = {"pending": ["a"], "delivered": ["b"], "last_delivery": 0}
        self.assertEqual(deliver.merge_into_spool(spool, ["a", "b", "c", "c"]), 1)
        self.assertEqual(spool["pending"], ["a", "c"])

    def test_urgent_lines_come_first_keeping_order(self):
        lines = ["12-11 10:00:00 DONE[pm] x", "12-11 10:00:01 BLOCKED[a] y", "12-11 10:00:02 NEWMSG[#c] z", "12-11 10:00:03 GONE[b]"]
        ordered = deliver.order_urgent_first(lines, deliver.DEFAULT_URGENT)
        self.assertEqual(ordered[:2], [lines[1], lines[3]])
        self.assertEqual(ordered[2:], [lines[0], lines[2]])

    def test_small_batch_inline_and_large_batch_goes_to_file(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"COWORK_STATE_DIR": directory}):
            text, path = deliver.build_prompt("pm", ["12-11 10:00:00 DONE[pm] a"] * 3, 15, NOW)
            self.assertIsNone(path)
            self.assertIn("DONE[pm] a", text)
            lines = [f"12-11 10:00:{i % 60:02d} DONE[pm] {i}" for i in range(40)]
            text, path = deliver.build_prompt("pm", lines, 15, NOW)
            self.assertEqual(path.parent.name, "deliveries")
            self.assertIn("40건", text)
            self.assertLess(len(text.splitlines()), 10)


class DeliverOnceTest(unittest.TestCase):
    def run_once(self, directory, new_lines, agent, now_seconds=1000.0, sent=True, settings=None):
        with mock.patch.dict(os.environ, {"COWORK_STATE_DIR": directory}), \
                mock.patch.object(deliver, "read_new_event_lines", return_value=new_lines), \
                mock.patch.object(deliver.herdr_io, "agent_info", return_value=agent), \
                mock.patch.object(deliver.herdr_io, "delivery_blocker", side_effect=lambda a: None if a and a["agent_status"] == "idle" else "상태 working"), \
                mock.patch.object(deliver.herdr_io, "send_prompt", return_value=sent) as send:
            result = deliver.deliver_once("pm", settings or {"min_interval_seconds": 60}, False, now_seconds)
            return result, send

    def test_working_agent_keeps_events_then_delivers_once_idle_without_duplicates(self):
        with tempfile.TemporaryDirectory() as directory:
            result, send = self.run_once(directory, ["L1", "L2"], {**IDLE, "agent_status": "working"})
            self.assertIn("보류", result)
            send.assert_not_called()
            result, send = self.run_once(directory, ["L2", "L3"], IDLE, 2000.0)
            self.assertEqual(result, "배달 3건")
            self.assertEqual(send.call_count, 1)
            result, send = self.run_once(directory, ["L3"], IDLE, 5000.0)
            self.assertEqual(result, "배달할 사건 없음")

    def test_min_interval_holds_back_second_batch(self):
        with tempfile.TemporaryDirectory() as directory:
            self.run_once(directory, ["L1"], IDLE, 1000.0)
            result, send = self.run_once(directory, ["L2"], IDLE, 1030.0)
            self.assertIn("최소 간격", result)
            send.assert_not_called()
            result, _ = self.run_once(directory, [], IDLE, 1100.0)
            self.assertEqual(result, "배달 1건")

    def test_failed_prompt_keeps_events_for_retry(self):
        with tempfile.TemporaryDirectory() as directory:
            result, _ = self.run_once(directory, ["L1"], IDLE, sent=False)
            self.assertIn("실패", result)
            result, _ = self.run_once(directory, [], IDLE, 2000.0)
            self.assertEqual(result, "배달 1건")


if __name__ == "__main__":
    unittest.main()
