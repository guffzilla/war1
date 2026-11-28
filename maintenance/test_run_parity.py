import io
import json
import unittest
from run_parity import fixture_cases, JSONStream


class StreamTests(unittest.TestCase):
    def test_chunk_boundaries_preserve_values(self):
        document = {"format_version": 1, "dispatcher": "0050a2f0", "source_sha256": "source",
                    "cases": [{"name": 'case"\\\u2603', "frames": [{"tick": 123456789, "x": -12.375e-12}]}]}
        for size in range(1, 32):
            metadata = {}
            self.assertEqual(list(fixture_cases(io.StringIO(json.dumps(document)), metadata, size)), document["cases"])
            self.assertEqual(metadata["source_sha256"], "source")

    def test_invalid_and_truncated_input(self):
        for text in ['{}', '{"cases":[]}', '{"format_version":1,"dispatcher":"0050a2f0","cases":[{}]}',
                     '{"format_version":1,"dispatcher":"0050a2f0","cases":[]',
                     '{"format_version":1,"dispatcher":"0050a2f0","cases":[]} trailing',
                     '{"format_version":1,"format_version":1}']:
            with self.assertRaises(ValueError):
                list(fixture_cases(io.StringIO(text), {}, 3))

    def test_oversized_single_value(self):
        stream = JSONStream(io.StringIO(json.dumps("a" * 100)), chunk=4, maximum=24)
        with self.assertRaises(ValueError):
            stream.value()


if __name__ == "__main__":
    unittest.main()
