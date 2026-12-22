"""Tests for the pre-commit secret scan in git/gitconfig: python -m unittest test_git_hooks (from the repository root).

They need git 2.54 or later and gitleaks. With REQUIRE_GITLEAKS set (CI), a missing one fails instead of skipping."""

import os
import pathlib
import random
import re
import shutil
import string
import subprocess
import tempfile
import unittest

GITCONFIG = pathlib.Path(__file__).resolve().parent / "git" / "gitconfig"


def git_version() -> tuple[int, ...]:
    out = subprocess.run(["git", "--version"], capture_output=True, text=True, check=True).stdout
    return tuple(int(n) for n in re.search(r"(\d+)\.(\d+)", out).groups())


READY = shutil.which("gitleaks") is not None and git_version() >= (2, 54)


def fake_token() -> str:
    """Shaped like a GitHub token and built at run time, so that this file passes the scan."""
    return "gh" + "p_" + "".join(random.Random(7).choices(string.ascii_letters + string.digits, k=36))


@unittest.skipUnless(READY or os.environ.get("REQUIRE_GITLEAKS"), "needs gitleaks and git 2.54 or later")
class SecretScan(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(tmp.cleanup)
        self.repo = pathlib.Path(tmp.name) / "repo"
        self.env = {**os.environ, "GIT_CONFIG_GLOBAL": str(GITCONFIG), "GIT_CONFIG_NOSYSTEM": "1"}
        subprocess.run(["git", "init", "-q", str(self.repo)], env=self.env, check=True)
        self.git("config", "user.email", "t@example.invalid")

    def git(self, *args, **env):
        return subprocess.run(["git", "-C", str(self.repo), *args], env={**self.env, **env}, capture_output=True,
                              text=True, encoding="utf-8", errors="replace")

    def commit(self, text, *args, **env):
        (self.repo / "file.txt").write_text(text, encoding="utf-8")
        self.git("add", "file.txt")
        return self.git("commit", "-m", "x", *args, **env)

    def commits(self):
        return len(self.git("log", "--format=%h").stdout.split())

    def test_a_clean_file_is_committed(self):
        run = self.commit("hello\n")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertNotIn("warning", run.stderr)
        self.assertEqual(self.commits(), 1)

    def test_a_token_is_refused_and_not_printed(self):
        run = self.commit(f"token = {fake_token()}\n")
        self.assertNotEqual(run.returncode, 0)
        self.assertEqual(self.commits(), 0)
        self.assertIn("file.txt", run.stdout + run.stderr)
        self.assertNotIn(fake_token(), run.stdout + run.stderr)

    def test_a_token_is_refused_with_commit_all(self):
        self.commit("hello\n")
        (self.repo / "file.txt").write_text(f"token = {fake_token()}\n", encoding="utf-8")
        self.assertNotEqual(self.git("commit", "-a", "-m", "x").returncode, 0)
        self.assertEqual(self.commits(), 1)

    def test_the_repositorys_own_hook_still_runs(self):
        hook = self.repo / ".git" / "hooks" / "pre-commit"
        hook.parent.mkdir(exist_ok=True)
        hook.write_text("#!/bin/sh\necho own hook >&2\nexit 1\n", encoding="utf-8", newline="\n")
        hook.chmod(0o755)
        run = self.commit("hello\n")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("own hook", run.stderr)

    def test_without_gitleaks_the_commit_passes_with_a_warning(self):
        folders = [f for f in os.environ["PATH"].split(os.pathsep) if f and not shutil.which("gitleaks", path=f)]
        run = self.commit("hello\n", PATH=os.pathsep.join(folders))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("not scanned for secrets", run.stderr)


if __name__ == "__main__":
    unittest.main()
