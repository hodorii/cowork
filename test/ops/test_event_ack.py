import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import event_ack as ack  # noqa: E402
import event_deliver as deliver  # noqa: E402

IDLE = {"name": "pm", "pane_id": "w:p1", "agent_status": "idle"}
LINE_A = "12-11 10:00:01 OVERDUE[pm] 1211-0001 impl-q 기한 초과(idle): /x"
LINE_B = "12-11 10:00:02 NEWMSG[#c] 질문"
SETTINGS = {"min_interval_seconds": 60, "remind_seconds": 1000}


class AckStoreTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        patcher = mock.patch.dict(os.environ, {"COWORK_STATE_DIR": self.directory.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(self.directory.cleanup)

    def test_event_id_is_stable_and_differs_per_line(self):
        self.assertEqual(ack.event_id(LINE_A), ack.event_id(LINE_A))
        self.assertNotEqual(ack.event_id(LINE_A), ack.event_id(LINE_B))
        self.assertRegex(ack.event_id(LINE_A), r"^E[0-9a-f]{6}$")

    def test_ack_by_id_removes_from_open_and_blocks_reregistration(self):
        ack.register("pm", [LINE_A, LINE_B], 100.0)
        self.assertEqual(ack.ack_ids("pm", [ack.event_id(LINE_A)]), 1)
        self.assertEqual([line for line, _ in ack.open_lines("pm")], [LINE_B])
        ack.register("pm", [LINE_A], 200.0)
        self.assertEqual([line for line, _ in ack.open_lines("pm")], [LINE_B])

    def test_ack_all_before_uses_event_timestamp(self):
        ack.register("pm", [LINE_A, LINE_B, "12-11 11:30:00 NEWMSG[#c] later"], 100.0)
        self.assertEqual(ack.ack_before("pm", "12-11 10:30"), 2)
        self.assertEqual(len(ack.open_lines("pm")), 1)

    def test_reminder_only_for_unacked_after_interval_once(self):
        ack.register("pm", [LINE_A, LINE_B], 100.0)
        ack.ack_ids("pm", [ack.event_id(LINE_A)])
        self.assertEqual(ack.due_reminders("pm", 1000, 600.0), [])
        due = ack.due_reminders("pm", 1000, 1200.0)
        self.assertEqual([line for line, _ in due], [LINE_B])
        ack.mark_reminded("pm", [ack.event_id(LINE_B)], 1200.0)
        self.assertEqual(ack.due_reminders("pm", 1000, 1500.0), [])
        self.assertEqual(len(ack.due_reminders("pm", 1000, 2300.0)), 1)

    def test_close_by_ledger_id_acks_overdue_for_that_id(self):
        ack.register("pm", [LINE_A, LINE_B], 100.0)
        self.assertEqual(ack.close_by_ledger_id("pm", "1211-0001"), 1)
        self.assertEqual([line for line, _ in ack.open_lines("pm")], [LINE_B])


class DeliverAckTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)

    def run_once(self, new_lines, now_seconds, settings=None, agent=IDLE):
        with mock.patch.dict(os.environ, {"COWORK_STATE_DIR": self.directory.name}), \
                mock.patch.object(deliver, "read_new_event_lines", return_value=new_lines), \
                mock.patch.object(deliver.herdr_io, "agent_info", return_value=agent), \
                mock.patch.object(deliver.herdr_io, "delivery_blocker", return_value=None), \
                mock.patch.object(deliver.herdr_io, "send_prompt", return_value=True) as send, \
                mock.patch.object(deliver.time, "sleep"):
            result = deliver.deliver_once("pm", settings or SETTINGS, False, now_seconds)
            return result, send

    def test_prompt_shows_ids_and_ack_hint(self):
        _, send = self.run_once([LINE_B], 1000.0)
        prompt = send.call_args[0][1]
        self.assertIn(f"[{ack.event_id(LINE_B)}] {LINE_B}", prompt)
        self.assertIn("agent-ack", prompt)

    def test_acked_event_is_never_reminded_and_unacked_is_reminded_once(self):
        with mock.patch.dict(os.environ, {"COWORK_STATE_DIR": self.directory.name}):
            self.run_once([LINE_A, LINE_B], 1000.0)
            ack.ack_ids("pm", [ack.event_id(LINE_A)])
            result, send = self.run_once([], 1500.0)
            self.assertEqual(result, "배달할 사건 없음")
            send.assert_not_called()
            result, send = self.run_once([], 2100.0)
            self.assertEqual(result, "배달 1건")
            self.assertIn(LINE_B, send.call_args[0][1])
            self.assertNotIn(LINE_A, send.call_args[0][1])
            result, _ = self.run_once([], 2200.0)
            self.assertEqual(result, "배달할 사건 없음")

    def test_restart_replay_of_acked_event_is_dropped(self):
        with mock.patch.dict(os.environ, {"COWORK_STATE_DIR": self.directory.name}):
            self.run_once([LINE_A], 1000.0)
            ack.ack_ids("pm", [ack.event_id(LINE_A)])
            (pathlib.Path(self.directory.name) / "deliver.pm.json").unlink()
            result, send = self.run_once([LINE_A], 3000.0)
            self.assertEqual(result, "배달할 사건 없음")
            send.assert_not_called()

    def test_done_line_is_not_delivered_and_closes_open_and_pending_overdue(self):
        with mock.patch.dict(os.environ, {"COWORK_STATE_DIR": self.directory.name}):
            self.run_once([LINE_A], 1000.0)
            done = "12-11 10:05:00 DONE[pm] 1211-0001 impl-q 완료 표식([끝:1211-0001]) 인정"
            result, send = self.run_once([done], 1100.0)
            self.assertEqual(result, "배달할 사건 없음")
            send.assert_not_called()
            self.assertEqual(ack.open_lines("pm"), [])

    def test_urgent_event_bypasses_min_interval(self):
        self.run_once([LINE_B], 1000.0)
        urgent = "12-11 10:00:09 BLOCKED[x] 승인 대기"
        result, _ = self.run_once([urgent], 1010.0)
        self.assertEqual(result, "배달 1건")
        result, _ = self.run_once(["12-11 10:00:10 NEWMSG[#c] 또"], 1020.0)
        self.assertIn("최소 간격", result)


if __name__ == "__main__":
    unittest.main()
