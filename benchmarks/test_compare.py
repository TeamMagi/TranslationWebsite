import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from benchmarks import compare


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "out.jsonl"
        self.rows = [
            {"id": "a", "tr": "Geliyorum.", "gold_en": ["I'm coming.", "I am coming."]},
            {"id": "b", "tr": "Gittim.", "gold_en": ["I went."]},
        ]
        self.results = [
            {"id": "b", "tr": "Gittim.", "translation": "I went.", "ms": 45},
            {"id": "a", "tr": "Geliyorum.", "translation": "I am coming.", "ms": 15},
        ]

    def test_matches_by_id_and_accepts_alternative_references(self):
        bleu, chrf, latency = compare.score(self.rows, self.results)
        self.assertAlmostEqual(bleu, 100)
        self.assertAlmostEqual(chrf, 100)
        self.assertEqual(latency, 30)

    def test_no_silent_subset_or_changed_input(self):
        a, b = self.results
        for results in [[a], [a, a, b], [a, dict(b, tr="Geldim.")], [a, dict(b, id="z")],
                        [a, dict(b, translation=" ")], [a, dict(b, ms=float("nan"))]]:
            with self.subTest(results=results), self.assertRaises(ValueError):
                compare.score(self.rows, results)

    def test_no_second_collection_into_the_same_file_even_after_timeout(self):
        translate = Mock(side_effect=["I am coming.", TimeoutError()])
        with self.assertRaises(TimeoutError):
            compare.collect(self.rows, self.path, translate)
        with self.assertRaises(FileExistsError):
            compare.collect(self.rows, self.path, translate)
        self.assertEqual(translate.call_count, 2)
        self.assertEqual(json.loads(self.path.read_text(encoding="utf-8"))["id"], "a")

    @patch.dict("os.environ", TRANSLATION_API_KEY="demo")
    @patch("http.client.HTTPSConnection")
    def test_only_the_original_source_is_sent(self, connection):
        client = connection.return_value
        response = client.getresponse.return_value
        response.status = 200
        response.read.return_value = b'{"choices":[{"finish_reason":"stop","message":{"content":"Hello."}}]}'
        translate = compare.chat_translator("https://example.org/tenant/v1/", "org/model")
        source = "  Günaydın! 🐑  " * 110
        self.assertEqual(translate(source), "Hello.")
        self.assertEqual(client.request.call_args.args, ("POST", "/tenant/v1/chat/completions"))
        body = json.loads(client.request.call_args.kwargs["body"])
        self.assertEqual(body["messages"][1], {"role": "user", "content": source})
        self.assertEqual(body["model"], "org/model")
        self.assertFalse(body["stream"])

    @patch.dict("os.environ", TRANSLATION_API_KEY="demo")
    @patch("http.client.HTTPSConnection")
    def test_reject_redirects_rate_limits_and_truncated_results(self, connection):
        response = connection.return_value.getresponse.return_value
        translate = compare.chat_translator("https://example.org/v1", "test")
        for status in (307, 429, 200):
            response.status = status
            response.read.return_value = b'{"choices":[{"finish_reason":"length","message":{"content":"Hi"}}]}'
            with self.assertRaises(ValueError):
                translate("Merhaba")
        self.assertEqual(connection.return_value.request.call_count, 3)
        self.assertEqual(connection.return_value.close.call_count, 3)

    def test_invalid_reference_stops_before_first_call(self):
        self.rows[-1]["gold_en"] = []
        translate = Mock()
        with self.assertRaises(ValueError):
            compare.collect(self.rows, self.path, translate)
        translate.assert_not_called()
        self.assertFalse(self.path.exists())

    def test_missing_latency_does_not_change_score(self):
        del self.results[0]["ms"]
        bleu, _, latency = compare.score(self.rows, self.results)
        self.assertAlmostEqual(bleu, 100)
        self.assertIsNone(latency)

    @patch("benchmarks.compare.chat_translator")
    def test_request_limit_covers_the_whole_dataset(self, factory):
        data = self.path.with_suffix(".json")
        data.write_text(json.dumps(self.rows), encoding="utf-8")
        args = ["compare", "chat", str(data), str(self.path), "--base-url",
                "https://example.org/v1", "--model", "test", "--max-requests"]
        with patch("sys.argv", args + ["1"]), patch("sys.stderr"), self.assertRaises(SystemExit):
            compare.main()
        factory.assert_not_called()
        self.assertFalse(self.path.exists())
        factory.return_value.side_effect = ["I am coming.", "I went."]
        with patch("sys.argv", args + ["2"]):
            compare.main()
        self.assertEqual(factory.return_value.call_count, 2)

    def test_invalid_key_or_endpoint(self):
        for base, key in [("http://example.org", "demo"), ("https://example.org/v1", ""),
                          ("https://example.org/v1?key=demo", "demo")]:
            with patch.dict("os.environ", TRANSLATION_API_KEY=key), self.assertRaises(ValueError):
                compare.chat_translator(base, "test")
