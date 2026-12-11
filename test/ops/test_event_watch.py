import datetime
import json
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import event_watch as watch  # noqa: E402

COMMENT_SOURCE = {"type": "github_issue_comments", "label": "#262", "repo": "o/r", "issue": 262, "workdir": "~"}
CHANNEL_SOURCE = {"type": "discord_channel", "label": "#채널", "channel_id": "9"}


def comment(comment_id, body="본문"):
    return {"id": comment_id, "user": {"login": "u"}, "created_at": "2026-12-11T02:00:00Z", "body": body, "html_url": "http://x"}


def message(message_id, content="글"):
    return {"id": str(message_id), "author": {"username": "n", "global_name": "이름"}, "timestamp": "2026-12-11T02:00:00+00:00", "content": content, "attachments": []}


class PollSourceTest(unittest.TestCase):
    def poll(self, source, state, fetched, fetch_name):
        emitted = []
        with mock.patch.object(watch, fetch_name, return_value=fetched):
            status = watch.poll_source(source, state, lambda *args: emitted.append(args), lambda: None)
        return status, emitted

    def test_first_run_sets_baseline_without_emitting(self):
        state = {}
        status, emitted = self.poll(COMMENT_SOURCE, state, [comment(5), comment(9)], "fetch_issue_comments")
        self.assertEqual(emitted, [])
        self.assertEqual(state[watch.source_key(COMMENT_SOURCE)], 9)
        self.assertIn("기준선", status)

    def test_only_newer_items_emitted_in_order_once(self):
        state = {watch.source_key(COMMENT_SOURCE): 5}
        items = [comment(9), comment(7), comment(5)]
        _, emitted = self.poll(COMMENT_SOURCE, state, items, "fetch_issue_comments")
        self.assertEqual([args[2].split()[0] for args in emitted], ["u", "u"])
        self.assertEqual(state[watch.source_key(COMMENT_SOURCE)], 9)
        _, emitted_again = self.poll(COMMENT_SOURCE, state, items, "fetch_issue_comments")
        self.assertEqual(emitted_again, [])

    def test_state_advances_per_item_via_commit(self):
        state = {watch.source_key(CHANNEL_SOURCE): 1}
        committed = []
        with mock.patch.object(watch, "fetch_channel_messages", return_value=[message(2), message(3)]):
            watch.poll_source(CHANNEL_SOURCE, state, lambda *a: None, lambda: committed.append(dict(state)))
        self.assertEqual([snap[watch.source_key(CHANNEL_SOURCE)] for snap in committed], [2, 3])

    def test_discord_kind_and_label(self):
        state = {watch.source_key(CHANNEL_SOURCE): 1}
        _, emitted = self.poll(CHANNEL_SOURCE, state, [message(2)], "fetch_channel_messages")
        self.assertEqual(emitted[0][:2], ("NEWMSG", "#채널"))


class FormatTest(unittest.TestCase):
    def test_event_line_shape_matches_events_log(self):
        now = datetime.datetime(2026, 12, 11, 15, 1, 2)
        line = watch.format_event_line(now, "NEWMSG", "#채널", "첫 줄\n둘째 줄")
        self.assertEqual(line, "12-11 15:01:02 NEWMSG[#채널] 첫 줄 둘째 줄")
        self.assertNotIn("\n", line)

    def test_long_text_is_cut(self):
        self.assertEqual(len(watch.one_line("가" * 999)), watch.EVENT_TEXT_LIMIT)


class StateFileTest(unittest.TestCase):
    def test_roundtrip_and_missing_or_broken_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / "s" / "state.json"
            self.assertEqual(watch.load_state(path), {})
            watch.save_state(path, {"k": 3})
            self.assertEqual(watch.load_state(path), {"k": 3})
            path.write_text("{깨짐", encoding="utf-8")
            self.assertEqual(watch.load_state(path), {})


class OwnerRoutingTest(unittest.TestCase):
    def test_owner_becomes_event_tag_and_label_moves_into_text(self):
        emitted = []
        source = {**CHANNEL_SOURCE, "owner": "review-ncp-lead"}
        with mock.patch.object(watch, "fetch_channel_messages", return_value=[message(2)]):
            watch.poll_source(source, {watch.source_key(source): 1}, lambda *a: emitted.append(a), lambda: None)
        self.assertEqual(emitted[0][:2], ("NEWMSG", "review-ncp-lead"))
        self.assertTrue(emitted[0][2].startswith("#채널 "))

    def test_intake_owner_line_carries_handoff_owner(self):
        emitted = []
        source = {**CHANNEL_SOURCE, "owner": "intake", "handoff_owner": "review-ncp-lead"}
        with mock.patch.object(watch, "fetch_channel_messages", return_value=[message(2)]):
            watch.poll_source(source, {watch.source_key(source): 1}, lambda *a: emitted.append(a), lambda: None)
        self.assertEqual(emitted[0][1], "intake")
        self.assertTrue(emitted[0][2].startswith("#채널 (넘길 곳 review-ncp-lead) "))


class ReportFilesTest(unittest.TestCase):
    def test_baseline_then_new_file_emits_name_only_with_owner_and_handoff(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = pathlib.Path(directory)
            (folder / "a-접수보고.md").write_text("고객 원문 같은 본문 NOSECRET", encoding="utf-8")
            source = {"type": "report_files", "label": "포럼", "dir": directory, "glob": "*-접수보고*.md", "owner": "intake", "handoff_owner": "review-ncp-lead"}
            state, emitted = {}, []
            self.assertIn("기준선 1", watch.poll_source(source, state, lambda *a: emitted.append(a), lambda: None))
            (folder / "b-접수보고.md").write_text("본문 NOSECRET", encoding="utf-8")
            (folder / "c-다른.md").write_text("x", encoding="utf-8")
            self.assertIn("새 1건", watch.poll_source(source, state, lambda *a: emitted.append(a), lambda: None))
            self.assertEqual(len(emitted), 1)
            self.assertEqual(emitted[0][:2], ("NEWREPORT", "intake"))
            self.assertIn("(넘길 곳 review-ncp-lead) b-접수보고.md", emitted[0][2])
            self.assertNotIn("NOSECRET", emitted[0][2])


class ReportFolderMissingTest(unittest.TestCase):
    def test_missing_folder_raises_and_keeps_state(self):
        source = {"type": "report_files", "label": "포럼", "dir": "/tmp/없는-보고서-폴더-xyz"}
        state = {watch.source_key(source): ["a.md", "b.md"]}
        with self.assertRaises(FileNotFoundError):
            watch.poll_source(source, state, lambda *a: None, lambda: None)
        self.assertEqual(state[watch.source_key(source)], ["a.md", "b.md"])


class SharedKeyTest(unittest.TestCase):
    def run_cycle(self, sources):
        old, new = {**CHANNEL_SOURCE, "enabled": False}, CHANNEL_SOURCE
        state = {watch.source_key(CHANNEL_SOURCE): 1}
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"COWORK_STATE_DIR": directory}), \
                mock.patch.object(watch, "fetch_channel_messages", return_value=[message(2), message(3)]):
            watch.poll_all({"sources": [old, new] if sources == "off-first" else [new, old]}, state, {}, False, pathlib.Path(directory) / "s.json")
            return (pathlib.Path(directory) / "events.log").read_text(encoding="utf-8").count("NEWMSG")

    def test_disabled_twin_does_not_erase_enabled_baseline(self):
        self.assertEqual(self.run_cycle("off-first"), 2)
        self.assertEqual(self.run_cycle("on-first"), 2)


class DisabledSourceTest(unittest.TestCase):
    def test_disabled_source_is_not_polled(self):
        disabled = {**CHANNEL_SOURCE, "enabled": False}
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"COWORK_STATE_DIR": directory}), \
                mock.patch.object(watch, "fetch_channel_messages") as fetch:
            statuses = watch.poll_all({"sources": [disabled]}, {}, {}, False, pathlib.Path(directory) / "s.json")
            fetch.assert_not_called()
            self.assertEqual(statuses, {})


class FailureIsolationTest(unittest.TestCase):
    def test_failing_source_does_not_block_others_and_alerts_once(self):
        config = {"failure_alert_after": 2, "sources": [COMMENT_SOURCE, CHANNEL_SOURCE]}
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"COWORK_STATE_DIR": directory}):
            state = {watch.source_key(CHANNEL_SOURCE): 1}
            streaks = {}
            path = pathlib.Path(directory) / "state.json"
            with mock.patch.object(watch, "fetch_issue_comments", side_effect=RuntimeError("실패")), \
                    mock.patch.object(watch, "fetch_channel_messages", return_value=[message(2)]):
                for _ in range(3):
                    statuses = watch.poll_all(config, state, streaks, False, path)
            events = (pathlib.Path(directory) / "events.log").read_text(encoding="utf-8").splitlines()
            self.assertEqual(sum("WATCHFAIL[#262]" in line for line in events), 1)
            self.assertEqual(sum("NEWMSG" in line for line in events), 1)
            self.assertIn("조회 실패", statuses["#262"])
            self.assertEqual(json.loads(path.read_text())[watch.source_key(CHANNEL_SOURCE)], 2)


if __name__ == "__main__":
    unittest.main()
