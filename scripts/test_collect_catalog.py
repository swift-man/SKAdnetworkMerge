import unittest
import io
from contextlib import redirect_stdout
from concurrent.futures import ProcessPoolExecutor
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from collect_catalog import approve, review, extract_ids, write_candidate, candidate_batch, replace_files


def digest(root, source_id):
    output = io.StringIO()
    with redirect_stdout(output):
        review(source_id, root)
    return output.getvalue().split()[-1]


class CollectorTests(unittest.TestCase):
    def test_concurrent_approvals_keep_both_entries(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "candidates").mkdir()
            sources = [{"name": name, "id": name, "sourceURL": "https://example.com"}
                       for name in ("admob", "applovin")]
            (root / "sources.json").write_text(json.dumps(sources))
            (root / "catalog.json").write_text('{"entries":[]}')
            for source in sources:
                write_candidate(root / "candidates" / (source["id"] + ".json"),
                                dict(source, identifiers=["cstr6suwn9.skadnetwork"]))
            reviewed = {source["id"]: digest(root, source["id"]) for source in sources}
            with ProcessPoolExecutor(max_workers=2) as pool:
                tasks = [pool.submit(approve, key, value, root) for key, value in reviewed.items()]
                for task in tasks:
                    task.result(timeout=30)
            catalog = json.loads((root / "catalog.json").read_text())
            self.assertEqual([row["id"] for row in catalog["entries"]], ["admob", "applovin"])

            approve("admob", digest(root, "admob"), root)
            updated = json.loads((root / "catalog.json").read_text())
            self.assertEqual([row["id"] for row in updated["entries"]], ["admob", "applovin"])

    def test_review_compares_only_selected_source(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "candidates").mkdir()
            old = {"id": "admob", "identifiers": ["keep", "old"]}
            other = {"id": "applovin", "identifiers": ["other"]}
            (root / "catalog.json").write_text(json.dumps({"entries": [old, other]}))
            candidate = {"id": "admob", "identifiers": ["KEEP", "new", "new"]}
            (root / "candidates/admob.json").write_text(json.dumps(candidate))
            output = io.StringIO()
            with redirect_stdout(output):
                review("admob", root)
            self.assertIn("추가 (1): new\n삭제 (1): old\n", output.getvalue())

    def test_catalog_change_after_review_requires_new_approval(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "candidates").mkdir()
            source = {"id": "admob", "name": "AdMob", "sourceURL": "https://example.com"}
            (root / "sources.json").write_text(json.dumps([source]))
            path = root / "catalog.json"
            entry = dict(source, identifiers=["cstr6suwn9.skadnetwork"])
            path.write_text(json.dumps({"entries": [entry]}))
            write_candidate(root / "candidates/admob.json",
                            dict(source, identifiers=["cstr6suwn9.skadnetwork", "4dzt52r2t5.skadnetwork"]))
            reviewed = digest(root, "admob")
            entry["identifiers"].append("v9wttpbfk9.skadnetwork")
            updated = json.dumps({"entries": [entry]})
            path.write_text(updated)
            with self.assertRaisesRegex(ValueError, "digest mismatch"):
                approve("admob", reviewed, root)
            self.assertEqual(path.read_text(), updated)
            self.assertFalse((root / "vendors").exists())
            approve("admob", digest(root, "admob"), root)
            self.assertNotIn("v9wttpbfk9.skadnetwork", path.read_text())

    def test_candidate_replaced_after_review_is_not_published(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "candidates").mkdir()
            source = {"id": "admob", "name": "AdMob", "sourceURL": "https://example.com"}
            (root / "sources.json").write_text(json.dumps([source]))
            (root / "catalog.json").write_text('{"entries":[]}')
            path = root / "candidates/admob.json"
            write_candidate(path, dict(source, identifiers=["cstr6suwn9.skadnetwork"]))
            output = io.StringIO()
            with redirect_stdout(output):
                review("admob", root)
            self.assertIn("cstr6suwn9.skadnetwork", output.getvalue())
            reviewed = output.getvalue().split()[-1]
            self.assertEqual(reviewed, digest(root, "admob"))
            write_candidate(path, dict(source, identifiers=["4dzt52r2t5.skadnetwork"]))
            with self.assertRaisesRegex(ValueError, "digest mismatch"):
                approve("admob", reviewed, root)
            self.assertEqual((root / "catalog.json").read_text(), '{"entries":[]}')
            self.assertFalse((root / "vendors").exists())

    def test_xml_comments_excluded(self):
        page = ("<pre>SKAdNetworkItems &lt;!--\n&lt;string&gt;4dzt52r2t5.skadnetwork&lt;/string&gt;\n--&gt;"
                "&lt;string&gt;cstr6suwn9.skadnetwork&lt;/string&gt;</pre>")
        self.assertEqual(extract_ids(page, "html"), ["cstr6suwn9.skadnetwork"])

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
                approve("admob", digest(root, "admob"), root)
            data["sourceURL"] = "https://other.example.com"
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "host"):
                approve("admob", digest(root, "admob"), root)
            for suffix in ("/bad path", "/bad\ttab", "/bad\n", "/bad%2", "/bad|path"):
                with self.subTest(suffix=suffix):
                    data["sourceURL"] = "https://example.com" + suffix
                    path.write_text(json.dumps(data))
                    with self.assertRaises(ValueError):
                        approve("admob", digest(root, "admob"), root)
                    self.assertEqual((root / "catalog.json").read_text(), '{"entries":[]}')
            data["sourceURL"] = "https://example.com/good%20path?x=1&y=2#section"
            path.write_text(json.dumps(data))
            approve("admob", digest(root, "admob"), root)
            entry = json.loads((root / "catalog.json").read_text())["entries"][0]
            self.assertEqual(entry["identifiers"], ["cstr6suwn9.skadnetwork"])

    def test_double_failure_preserves_backup_and_reports_path(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            catalog = root / "catalog.json"
            catalog.write_bytes(b"original")
            document = root / "vendor.md"
            document.write_bytes(b"uncommitted")
            replace = Path.replace

            def fail_catalog_and_rollback(path, destination):
                if destination == catalog or path.suffix == ".old":
                    raise OSError("write failed")
                return replace(path, destination)

            with patch.object(Path, "replace", fail_catalog_and_rollback):
                with self.assertRaises(RuntimeError) as caught:
                    replace_files({document: "new", catalog: "{}"})
            backup = next(file for file in root.glob(".skan-stage-*/*.old")
                          if file.read_bytes() == b"uncommitted")
            self.assertIn(str(backup.resolve()), str(caught.exception))
            self.assertEqual(catalog.read_bytes(), b"original")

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
