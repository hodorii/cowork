import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "ops"))
import event_watch as watch  # noqa: E402
import kakao_ax  # noqa: E402

SOURCE = {"type": "kakao_mac_ax", "label": "카톡#이노베이션-고도화", "room": "이노베이션-고도화", "owner": "intake",
          "handoff_owner": "review-adv-lead", "min_idle_seconds": 60, "interval_seconds": 300, "stale_seconds": 1800}


class FakeMac:
    def __init__(self, idle=120, lines=None, fails=False):
        self.idle, self.lines, self.fails, self.reads = idle, lines or [], fails, 0

    def read_idle_seconds(self):
        return self.idle

    def read_room_lines(self, room):
        self.reads += 1
        if self.fails:
            raise RuntimeError("AX 읽기 실패")
        return list(self.lines)


def poll(mac, state, now, emitted=None):
    emitted = [] if emitted is None else emitted
    status = kakao_ax.poll_kakao(SOURCE, state, lambda *args: emitted.append(args), lambda: None, mac, now)
    return status, emitted


class KakaoAxTest(unittest.TestCase):
    def test_first_read_is_baseline_without_events(self):
        state, mac = {}, FakeMac(lines=["a: 안녕", "b: 반가워"])
        status, emitted = poll(mac, state, 1000)
        self.assertIn("기준선", status)
        self.assertEqual(emitted, [])

    def test_only_new_lines_are_emitted_once_with_handoff_label(self):
        state, mac = {}, FakeMac(lines=["a: 1", "b: 2"])
        poll(mac, state, 1000)
        mac.lines = ["a: 1", "b: 2", "c: 새 글"]
        status, emitted = poll(mac, state, 1400)
        self.assertEqual(emitted, [("NEWMSG", "intake", "카톡#이노베이션-고도화 (넘길 곳 review-adv-lead) c: 새 글")])
        _, emitted = poll(mac, state, 1800)
        self.assertEqual(emitted, [])

    def test_identical_repeated_text_is_counted_by_occurrence(self):
        state, mac = {}, FakeMac(lines=["a: ㅇㅇ"])
        poll(mac, state, 1000)
        mac.lines = ["a: ㅇㅇ", "a: ㅇㅇ"]
        _, emitted = poll(mac, state, 1400)
        self.assertEqual(len(emitted), 1)

    def test_busy_mac_defers_without_reading(self):
        state, mac = {}, FakeMac(idle=10, lines=["a: 1"])
        status, emitted = poll(mac, state, 1000)
        self.assertIn("미룸", status)
        self.assertEqual(mac.reads, 0)

    def test_interval_skips_polls_in_between(self):
        state, mac = {}, FakeMac(lines=["a: 1"])
        poll(mac, state, 1000)
        status, _ = poll(mac, state, 1100)
        self.assertIn("주기 전", status)
        self.assertEqual(mac.reads, 1)

    def test_unread_for_stale_seconds_raises_one_watchfail(self):
        state, mac = {}, FakeMac(lines=["a: 1"])
        poll(mac, state, 1000)
        mac.idle = 5
        _, emitted = poll(mac, state, 1400)
        self.assertEqual(emitted, [])
        _, emitted = poll(mac, state, 3000)
        self.assertEqual([item[0] for item in emitted], ["WATCHFAIL"])
        _, emitted = poll(mac, state, 3400)
        self.assertEqual(emitted, [])

    def test_read_error_counts_as_unread_and_recovery_rearms_alert(self):
        state, mac = {}, FakeMac(lines=["a: 1"])
        poll(mac, state, 1000)
        mac.fails = True
        _, emitted = poll(mac, state, 3000)
        self.assertEqual([item[0] for item in emitted], ["WATCHFAIL"])
        mac.fails = False
        poll(mac, state, 3400)
        mac.idle = 5
        _, emitted = poll(mac, state, 5400)
        self.assertEqual([item[0] for item in emitted], ["WATCHFAIL"])

    def test_source_key_and_dispatch_through_poll_source(self):
        self.assertEqual(watch.source_key(SOURCE), "kakao:이노베이션-고도화")
        state, emitted = {}, []
        watch.poll_source(SOURCE, state, lambda *a: emitted.append(a), lambda: None, False, kakao_mac=FakeMac(lines=["a: 1"]))
        self.assertIn("kakao:이노베이션-고도화", state)


if __name__ == "__main__":
    unittest.main()
