import unittest
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from collect_catalog import approve, extract_ids, write_candidate, candidate_batch, replace_files


class CollectorTests(unittest.TestCase):
    def test_batch_tracks_content_only(self):
        with TemporaryDirectory() as temp:
            path = Path(temp) / "admob.json"
            write_candidate(path, {"identifiers": ["a"], "collectedAt": "yesterday"})
            batch = candidate_batch([path])
            write_candidate(path, {"identifiers": ["a"], "collectedAt": "today"})
            self.assertEqual(batch, candidate_batch([path]))
            write_candidate(path, {"identifiers": ["b"]})
            self.assertNotEqual(batch, candidate_batch([path]))

    def test_failed_write_preserves_original(self):
        with TemporaryDirectory() as temp:
            path = Path(temp) / "admob.json"
            path.write_text("original")
            with patch.object(Path, "replace", side_effect=OSError):
                with self.assertRaises(OSError):
                    write_candidate(path, {"id": "admob"})
            self.assertEqual(path.read_text(), "original")
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_approval_requires_https_and_normalizes_ids(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "sources.json").write_text('[{"id":"admob","name":"AdMob","sourceURL":"https://example.com"}]')
            (root / "catalog.json").write_text('{"entries":[]}')
            (root / "candidates").mkdir()
            path = root / "candidates/admob.json"
            data = {"id": "admob", "sourceURL": "http://example.com", "identifiers": ["CSTR6SUWN9.skadnetwork", "cstr6suwn9.skadnetwork"]}
            path.write_text(json.dumps(data))
            with self.assertRaises(ValueError):
                approve("admob", root)
            data["sourceURL"] = "https://other.example.com"
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "host"):
                approve("admob", root)
            data["sourceURL"] = "https://example.com"
            path.write_text(json.dumps(data))
            approve("admob", root)
            entry = json.loads((root / "catalog.json").read_text())["entries"][0]
            self.assertEqual(entry["identifiers"], ["cstr6suwn9.skadnetwork"])

    def test_catalog_failure_restores_vendor_document(self):
        with TemporaryDirectory() as temp:
            catalog = Path(temp) / "catalog.json"
            catalog.write_bytes(b"original")
            document = Path(temp) / "업체.md"
            replace = Path.replace

            def fail_catalog(path, destination):
                if destination == catalog:
                    raise OSError("disk error")
                return replace(path, destination)

            for previous in (None, b"old doc"):
                if previous:
                    document.write_bytes(previous)
                with patch.object(Path, "replace", fail_catalog):
                    with self.assertRaises(OSError):
                        replace_files({document: "새 문서", catalog: "{}"})
                self.assertEqual(catalog.read_bytes(), b"original")
                self.assertEqual(document.read_bytes() if document.exists() else None, previous)

    def test_ignore_partial_identifiers(self):
        valid = "cstr6suwn9.skadnetwork"
        other = "4dzt52r2t5.skadnetwork"
        values = [valid, other + ".invalid", "bad-" + other, other + "_extra", "url/" + other]
        self.assertEqual(extract_ids(json.dumps(values), "json"), [valid])
        xml = "".join(f"<string>{value}</string>" for value in values)
        self.assertEqual(extract_ids(f"<pre>SKAdNetworkItems{xml.replace('<', '&lt;')}</pre>", "html"), [valid])

    def test_json_requires_valid_json_and_nonempty_ids(self):
        self.assertEqual(extract_ids('{"ids": ["CSTR6SUWN9.skadnetwork", "cstr6suwn9.skadnetwork"]}', "json"), ["cstr6suwn9.skadnetwork"])
        with self.assertRaises(ValueError):
            extract_ids("<html>Error</html>", "json")
        with self.assertRaises(ValueError):
            extract_ids('{"error": "unavailable"}', "json")

    def test_html_scopes_extraction_to_skadnetwork_code_blocks(self):
        page = 'outside: 4dzt52r2t5.skadnetwork<pre>&lt;key&gt;SKAdNetworkItems&lt;/key&gt;<span>cstr6suwn9.skadnetwork</span></pre>'
        self.assertEqual(extract_ids(page, "html"), ["cstr6suwn9.skadnetwork"])
        with self.assertRaises(ValueError):
            extract_ids("<p>cstr6suwn9.skadnetwork</p>", "html")


if __name__ == "__main__":
    unittest.main()
