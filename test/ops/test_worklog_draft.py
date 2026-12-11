import datetime
import sys
import pathlib
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import worklog_draft as draft  # noqa: E402

DAY = datetime.date(2026, 12, 11)


def epoch(hour, minute, day=DAY):
    return int(datetime.datetime.combine(day, datetime.time(hour, minute)).timestamp())


def ledger_row(owner, target, ts, state="open", order="/x/20261211-0900-작업.md"):
    return "\t".join(["id", str(ts), owner, target, order, "/x/out.md", "0", state])


class DraftTest(unittest.TestCase):
    def test_ledger_only_pm_orders_of_the_day(self):
        lines = [
            ledger_row("pm", "review-ncp-lead", epoch(9, 5)),
            ledger_row("review-ncp-lead", "impl-a", epoch(9, 6)),
            ledger_row("pm", "old", epoch(9, 7, DAY - datetime.timedelta(days=3))),
        ]
        orders, open_orders = draft.parse_ledger(lines, DAY, "pm")
        self.assertEqual([o[:2] for o in orders], [("09:05", "지시")])
        self.assertEqual(len(open_orders), 1)

    def test_events_done_and_progress_and_decisions(self):
        self.assertEqual(draft.parse_events(["12-11 10:30:05 DONE[pm] id tgt 산출물 도착: /a/b.md", "12-10 10:30:05 DONE[pm] id tgt 산출물 도착: /a/c.md"], DAY, "pm"),
                         [("10:30", "완료", "tgt → b.md")])
        self.assertEqual(draft.parse_progress_report(["- 12-11 11:02 x: [일] 끝", "- 12-10 11:02 y: 어제"], DAY),
                         [("11:02", "보고", "x: [일] 끝")])
        decisions = ["- 추가(2026-12-11 08:55, 사용자) — 결정 문장", "- 추가(2026-12-10 08:55, 사용자) — 어제", "12-11 23:15 pm 교체 인수"]
        self.assertEqual([d[0] for d in draft.parse_decisions(decisions, DAY)], ["08:55", "23:15"])

    def test_since_filter_sorting_and_empty(self):
        text = draft.build_draft(DAY, "10:00", [], [], ["- 12-11 09:00 a: 이전", "- 12-11 12:00 b: 이후", "- 12-11 10:30 c: 중간"], [], "pm")
        self.assertIn("## 10:30~12:00", text)
        self.assertNotIn("이전", text)
        self.assertLess(text.index("중간"), text.index("이후"))
        self.assertIn("사실 없음", draft.build_draft(DAY, "23:59", [], [], [], [], "pm"))

    def test_other_agent_name_selects_its_own_orders_and_done_events(self):
        lines = [ledger_row("pm", "x", epoch(9, 5)), ledger_row("review-ncp-lead", "impl-a", epoch(9, 6))]
        orders, _ = draft.parse_ledger(lines, DAY, "review-ncp-lead")
        self.assertEqual([o[:2] for o in orders], [("09:06", "지시")])
        events = ["12-11 10:30:05 DONE[review-ncp-lead] id tgt 산출물 도착: /a/b.md", "12-11 10:31:05 DONE[pm] id tgt 산출물 도착: /a/c.md"]
        self.assertEqual(len(draft.parse_events(events, DAY, "review-ncp-lead")), 1)


if __name__ == "__main__":
    unittest.main()
