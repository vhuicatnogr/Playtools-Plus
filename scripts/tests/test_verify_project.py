import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("verify_project", Path(__file__).resolve().parents[1] / "verify_project.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class OpenStepParserTests(unittest.TestCase):
    def test_comments_quoted_paths_arrays_and_escapes(self):
        source = r'// header' + '\n' + r'{ /* c */ path = "a b/file.swift"; values = (a, b,); script = "echo \"ok\"\n"; }'
        parsed = module.OpenStepParser(source).parse()
        self.assertEqual(parsed["path"], "a b/file.swift")
        self.assertEqual(parsed["values"], ["a", "b"])
        self.assertEqual(parsed["script"], 'echo "ok"\n')

    def test_duplicate_object_definitions_rejected(self):
        with self.assertRaisesRegex(module.ProjectError, "duplicate key"):
            module.OpenStepParser("{ UUID = {}; UUID = {}; }").parse()

    def test_missing_semicolon_rejected(self):
        with self.assertRaises(module.ProjectError):
            module.OpenStepParser("{ a = b }").parse()

    def test_unterminated_comment_rejected(self):
        with self.assertRaisesRegex(module.ProjectError, "unterminated comment"):
            module.OpenStepParser("{ /* missing").parse()

    def test_unterminated_array_rejected(self):
        with self.assertRaises(module.ProjectError):
            module.OpenStepParser("{ values = (a, b; }").parse()

    def test_trailing_junk_rejected(self):
        with self.assertRaisesRegex(module.ProjectError, "trailing content"):
            module.OpenStepParser("{} garbage").parse()


if __name__ == "__main__":
    unittest.main()
