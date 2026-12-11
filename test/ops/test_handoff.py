import datetime
import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import handoff  # noqa: E402
import handoff_state as state  # noqa: E402

TEMPLATE = (pathlib.Path(__file__).resolve().parents[2] / "ops/templates/HANDOFF-TEMPLATE.md").read_text(encoding="utf-8")
NOW = datetime.datetime(2026, 12, 11, 15, 0)


def row(owner, ts, status, order="/x/a.md", target="t"):
    return "\t".join(["id", str(ts), owner, target, order, "/o", "0", status])


class StateTest(unittest.TestCase):
    def test_open_orders_of_owner_only_newest_first_with_cap(self):
        lines = [row("pm", 100 + i, "open", f"/x/{i}.md") for i in range(30)] + [row("pm", 5, "done"), row("other", 6, "open")]
        shown, total = state.open_orders(lines, "pm")
        self.assertEqual((len(shown), total), (state.OPEN_ORDER_LIMIT, 30))
        self.assertTrue(shown[0].startswith("t ← 29.md"))

    def test_waiting_add_and_done_by_number(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / "w.md"
            state.write_waiting(path, ["a", "b", "c"])
            items = state.read_waiting(path)
            del items[1]
            state.write_waiting(path, items)
            self.assertEqual(state.read_waiting(path), ["a", "c"])


class WaitingTest(unittest.TestCase):
    def test_done_by_unique_text_and_ambiguous_is_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory) / "w.md"
            state.write_waiting(path, ["A 건", "B 건", "B 두번째"])
            state.edit_waiting(path, lambda items: items.append("줄\n바꿈"))
            self.assertEqual(state.read_waiting(path)[-1], "줄 바꿈")


class WatchLinesTest(unittest.TestCase):
    def test_current_sources_listed_with_close_condition_and_common_hidden(self):
        import json
        with tempfile.TemporaryDirectory() as directory:
            watch = pathlib.Path(directory) / "w.json"
            watch.write_text(json.dumps({"sources": [
                {"owner": "other", "label": "#남의것"},
                {"owner": "me", "label": "#12", "reason": "고도화", "added": "12-01", "close_when": "승인 끝"},
                {"owner": "me", "label": "DM", "enabled": False}, {"owner": "intake", "handoff_owner": "me", "label": "#포럼"}]}), encoding="utf-8")
            lines = handoff.current_watch_lines({"repo_root": pathlib.Path(directory), "event_watch_config": "w.json"}, "me")
            text = "\n".join(lines)
            self.assertIn("#12 [받는 팬] — 고도화 (추가 12-01, 닫는 조건: 승인 끝)", text)
            self.assertIn("DM", text)
            self.assertIn("[꺼짐]", text)
            self.assertNotIn("#남의것", text)
            self.assertIn("#포럼 [넘김받는 곳]", text)


class HandoffDocTest(unittest.TestCase):
    AGENT = {"pane_id": "w:p9", "agent_session": {}}

    def test_render_fills_template_sections_and_keeps_placeholders_out(self):
        text = handoff.render_handoff(TEMPLATE, "pm", self.AGENT, "/r/ROLE.md", {"open": ["지시1"], "waiting": [], "done": ["끝1"]},
                                      ["- x w:p2 (idle)"], "메모", NOW, "261211a")
        self.assertIn("- 지시1", text)
        self.assertIn("## 답 대기\n- 없음", text)
        self.assertIn("- 끝1", text)
        self.assertIn("/r/ROLE.md", text)
        self.assertIn("w:p9", text)
        self.assertIn("## 인계 판단 메모(옛 세션)\n메모", text)
        self.assertNotIn("<이름>", text)
        self.assertNotIn("<팬 id>", text)

    def test_worklog_block_detected_by_pane_id_or_name_only_in_headings(self):
        log = "## 10:00~11:00 · 일 (pm-old, w:p9)\n본문 w:p7\n## 12:00 · 다른 (x)\n"
        self.assertTrue(handoff.has_worklog_block(log, "w:p9"))
        self.assertFalse(handoff.has_worklog_block(log, "w:p7"))
        self.assertFalse(handoff.has_worklog_block("## 10:00 · 일 (pm-old, w:p90)\n", "w:p9"))
        self.assertFalse(handoff.has_worklog_block("## 10:00 · 일 (pm-old, w:p3)\n", "w:p9"))

    def test_worklog_block_accepts_pane_label_title_with_original_or_old_name(self):
        title = "## 15:30~18:30 · review-doc-style — 문체 조사 (review-doc-style, 팬 wW:pJQ, 인계 261211)\n"
        self.assertTrue(handoff.has_worklog_block(title, "wW:pJQ"))
        self.assertTrue(handoff.has_worklog_block("## 10:00 · 일 (review-doc-style-old, 팬 wW:pJQ)\n", "wW:pJQ"))
        self.assertFalse(handoff.has_worklog_block(title, "wW:pJ"))
        self.assertFalse(handoff.has_worklog_block(title, "wW:pJK"))


if __name__ == "__main__":
    unittest.main()
