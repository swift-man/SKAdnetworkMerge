import unittest
from collect_catalog import extract_ids


class CollectorTests(unittest.TestCase):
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
