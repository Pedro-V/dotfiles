"""Tests for the generated files in link_maker.py: python -m unittest test_link_maker (from the repository root)."""

import pathlib
import tempfile
import unittest
from unittest import mock

import link_maker as lm


class Generated(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = pathlib.Path(tmp.name)
        self.repo, self.home = root / "repo", root / "home"
        (self.repo / "git").mkdir(parents=True)
        self.home.mkdir()
        (self.repo / "git" / "gitconfig").write_text("[core]\n\teditor = vim\n", encoding="utf-8")
        for name, value in (("REPO_DIR", self.repo), ("HOME_DIR", self.home)):
            patcher = mock.patch.object(lm, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.dest = self.home / ".gitconfig"
        self.sources = ("git/gitconfig", "~/.gitconfig.local")

    def run_one(self, **kw):
        with mock.patch.object(lm, "report", lambda level, msg, opts: self.reports.append(level)):
            self.reports = []
            ok = lm.generate_one(self.dest, self.sources, lm.Options(quiet=True, **kw))
        return ok, self.reports

    def test_inlines_sources_without_an_include(self):
        (self.home / ".gitconfig.local").write_text("[safe]\n\tdirectory = C:/x\n", encoding="utf-8")
        self.assertEqual(self.run_one(), (True, ["generated"]))
        text = self.dest.read_text(encoding="utf-8")
        self.assertNotIn("[include]", text)
        self.assertLess(text.index("editor = vim"), text.index("directory = C:/x"))  # local lines override
        self.assertEqual(self.run_one(), (True, ["current"]))

    def test_unchanged_output_is_touched_so_the_startup_check_settles(self):
        import os
        self.run_one()
        os.utime(self.dest, (0, 0))
        self.assertEqual(self.run_one(), (True, ["current"]))
        src = self.repo / "git" / "gitconfig"
        self.assertGreaterEqual(self.dest.stat().st_mtime, src.stat().st_mtime)

    def test_missing_local_source_is_optional(self):
        self.assertEqual(self.run_one(), (True, ["generated"]))

    def test_source_change_regenerates_without_backup(self):
        self.run_one()
        (self.repo / "git" / "gitconfig").write_text("[core]\n\teditor = nvim\n", encoding="utf-8")
        self.assertEqual(self.run_one(), (True, ["generated"]))
        self.assertIn("nvim", self.dest.read_text(encoding="utf-8"))
        self.assertEqual([p.name for p in self.home.iterdir()], [".gitconfig"])

    def test_edit_since_generated_fails_until_overwrite_all(self):
        self.run_one()
        with self.dest.open("a", encoding="utf-8", newline="\n") as f:  # as `git config --global` would
            f.write("[safe]\n\tdirectory = C:/y\n")
        self.assertEqual(self.run_one(), (False, ["fail"]))
        self.assertEqual(self.run_one(dry_run=True), (False, ["fail"]))
        self.assertEqual(self.run_one(overwrite_all=True), (True, ["backup", "generated"]))
        self.assertNotIn("C:/y", self.dest.read_text(encoding="utf-8"))

    def test_foreign_file_is_backed_up_when_replaced(self):
        self.dest.write_text("[include]\n\tpath = elsewhere\n", encoding="utf-8")
        self.assertEqual(self.run_one(dry_run=True), (True, ["would"]))
        self.assertEqual(self.run_one(overwrite_all=True), (True, ["backup", "generated"]))
        self.assertEqual(len(list(self.home.glob(".gitconfig.bak-*"))), 1)

    def test_startup_run_never_prompts_over_a_foreign_file(self):
        self.dest.write_text("[user]\n\tname = x\n", encoding="utf-8")
        with mock.patch.object(lm, "prompt_overwrite", side_effect=AssertionError("prompted")):
            self.assertEqual(self.run_one(interactive=False), (False, ["fail"]))
        self.assertEqual(self.dest.read_text(encoding="utf-8"), "[user]\n\tname = x\n")

    def test_missing_repo_source_fails(self):
        (self.repo / "git" / "gitconfig").unlink()
        self.assertEqual(self.run_one(), (False, ["fail"]))


if __name__ == "__main__":
    unittest.main()
