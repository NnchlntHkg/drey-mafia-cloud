import unittest
from unittest.mock import patch

from app import app


class SnakeTests(unittest.TestCase):
    def setUp(self):
        self.client = app.test_client()

    @patch("app.get_conn")
    def test_bad_scores_never_reach_db(self, connect):
        for nick, score, ms, status in [
            ("", 1, 60, 400),
            ("snake", 0, 60, 400),
            ("snake", 398, 30000, 422),
            ("snake", 2, 119, 422),
        ]:
            with self.subTest(nick=nick, score=score):
                response = self.client.post("/api/scores", json={
                    "nickname": nick, "score": score, "duration_ms": ms
                })
                self.assertEqual(response.status_code, status)
        connect.assert_not_called()
