"""Tests for the generated files in link_maker.py: python -m unittest test_link_maker (from the repository root)."""

import os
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


def can_symlink() -> bool:
    with tempfile.TemporaryDirectory() as tmp:
        target = pathlib.Path(tmp) / "target"
        target.write_text("x", encoding="utf-8")
        try:
            (pathlib.Path(tmp) / "link").symlink_to(target)
        except OSError:
            return False
    return True


CAN_SYMLINK = can_symlink()
PROFILE_DEST = "{Documents}/PowerShell/Microsoft.PowerShell_profile.ps1"
PROFILE_SOURCE = "shell/Microsoft.PowerShell_profile.ps1"


class Fixture(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = pathlib.Path(tmp.name)
        self.repo, self.home, self.docs = root / "repo", root / "home", root / "Docs" / "Documentos"
        (self.repo / "git").mkdir(parents=True)
        (self.repo / "shell").mkdir()
        (self.repo / "editor" / "vscode").mkdir(parents=True)
        self.home.mkdir()
        (self.repo / "git" / "gitconfig").write_text("[core]\n\teditor = vim\n", encoding="utf-8")
        (self.repo / PROFILE_SOURCE).write_text("# profile\n", encoding="utf-8")
        for name in ("settings.json", "keybindings.json", "chatLanguageModels.json"):
            (self.repo / "editor" / "vscode" / name).write_text("{}\n", encoding="utf-8")
        for name, value in (("REPO_DIR", self.repo), ("HOME_DIR", self.home)):
            patcher = mock.patch.object(lm, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def reported(self, func, *args, **kw):
        levels = []
        with mock.patch.object(lm, "report", lambda level, msg, opts: levels.append(level)):
            ok = func(*args, **kw)
        return ok, levels


class DocumentsToken(Fixture):
    def test_token_resolves_through_the_documents_lookup(self):
        with mock.patch.object(lm, "documents_dir", return_value=self.docs):
            self.assertEqual(lm.dest_path("{Documents}/PowerShell/p.ps1"), self.docs / "PowerShell" / "p.ps1")
            self.assertEqual(lm.resolve_dest({"win32": "{Documents}/x", "linux": "{Documents}/x"}),
                             self.docs / "x")
            self.assertEqual(lm.dest_path(".gitconfig"), self.home / ".gitconfig")  # no token: home directory

    def test_lookup_falls_back_to_home_documents(self):
        with mock.patch.object(lm, "IS_WINDOWS", False):
            self.assertEqual(lm.documents_dir(), self.home / "Documents")
        if lm.IS_WINDOWS:
            with mock.patch("winreg.OpenKey", side_effect=OSError):
                self.assertEqual(lm.documents_dir(), self.home / "Documents")


class ProfileStub(Fixture):
    def setUp(self):
        super().setUp()
        self.dest = self.docs / "PowerShell" / "Microsoft.PowerShell_profile.ps1"
        self.spec = lm.GENERATED[PROFILE_DEST]["win32"]

    def run_one(self, **kw):
        return self.reported(lm.generate_one, self.dest, self.spec, lm.Options(quiet=True, **kw))

    def test_writes_a_dot_source_line_and_is_then_current(self):
        self.assertEqual(self.run_one(), (True, ["generated"]))
        lines = self.dest.read_text(encoding="utf-8").splitlines()
        self.assertTrue(lines[0].startswith(lm.GENERATED_MARK))
        self.assertTrue(lines[1].startswith("# sha256 "))
        self.assertEqual(lines[2:], [f". '{self.repo / PROFILE_SOURCE}'"])
        self.assertEqual(self.run_one(), (True, ["current"]))

    def test_single_quotes_in_the_path_are_doubled(self):
        quoted = self.repo.parent / "o'brien"
        with mock.patch.object(lm, "REPO_DIR", quoted):
            body = lm.render(self.spec).splitlines()[2]
        expected = str(quoted / PROFILE_SOURCE).replace("'", "''")
        self.assertIn("o''brien", expected)
        self.assertEqual(body, ". '" + expected + "'")

    def test_repository_inside_home_is_dot_sourced_relative_to_home(self):
        with mock.patch.object(lm, "HOME_DIR", self.repo.parent):
            body = lm.render(self.spec).splitlines()[2]
        self.assertEqual(body, r". (Join-Path $HOME 'repo\shell\Microsoft.PowerShell_profile.ps1')")

    def test_relative_stub_is_the_same_for_every_home(self):
        bodies = set()
        for home in (pathlib.Path("C:/Users/a"), pathlib.Path("D:/Profiles/b")):
            with mock.patch.object(lm, "HOME_DIR", home), \
                    mock.patch.object(lm, "REPO_DIR", home / "repos" / "dotfiles"):
                bodies.add(lm.render(self.spec))
        self.assertEqual(len(bodies), 1)

    def test_single_quotes_in_a_relative_path_are_doubled(self):
        with mock.patch.object(lm, "HOME_DIR", self.repo.parent), \
                mock.patch.object(lm, "REPO_DIR", self.repo.parent / "o'brien"):
            body = lm.render(self.spec).splitlines()[2]
        self.assertEqual(body, r". (Join-Path $HOME 'o''brien\shell\Microsoft.PowerShell_profile.ps1')")

    def test_old_profile_is_backed_up_with_overwrite_all(self):
        self.dest.parent.mkdir(parents=True)
        self.dest.write_text("# my old profile\n", encoding="utf-8")
        self.assertEqual(self.run_one(dry_run=True), (True, ["would"]))
        self.assertEqual(self.run_one(overwrite_all=True), (True, ["backup", "generated"]))
        backups = list(self.dest.parent.glob("*.bak-*"))
        self.assertEqual([b.read_text(encoding="utf-8") for b in backups], ["# my old profile\n"])
        self.assertTrue(self.dest.read_text(encoding="utf-8").startswith(lm.GENERATED_MARK))

    def test_old_profile_fails_non_interactively_without_prompting(self):
        self.dest.parent.mkdir(parents=True)
        self.dest.write_text("# my old profile\n", encoding="utf-8")
        with mock.patch.object(lm, "prompt_overwrite", side_effect=AssertionError("prompted")):
            self.assertEqual(self.run_one(interactive=False), (False, ["fail"]))
        self.assertEqual(self.dest.read_text(encoding="utf-8"), "# my old profile\n")

    def test_hand_edited_stub_fails_until_overwrite_all(self):
        self.run_one()
        with self.dest.open("a", encoding="utf-8", newline="\n") as f:
            f.write("$env:X = 1\n")
        self.assertEqual(self.run_one(), (False, ["fail"]))
        self.assertEqual(self.run_one(overwrite_all=True), (True, ["backup", "generated"]))
        self.assertNotIn("$env:X", self.dest.read_text(encoding="utf-8"))

    def test_startup_refresh_covers_only_the_gitconfig(self):
        startup = [d for d, e in lm.GENERATED.items() if getattr(lm.platform_value(e), "startup", False)]
        self.assertEqual(startup, [".gitconfig"])

    def test_profile_is_not_a_link(self):
        self.assertNotIn(PROFILE_SOURCE, lm.LINKS)


@unittest.skipUnless(CAN_SYMLINK, "symlinks cannot be created here")
class SymlinkedGitconfig(Fixture):
    def setUp(self):
        super().setUp()
        self.dest = self.home / ".gitconfig"
        self.source = self.repo / "git" / "gitconfig"
        self.spec = lm.GENERATED[".gitconfig"]

    def run_one(self, **kw):
        return self.reported(lm.generate_one, self.dest, self.spec, lm.Options(quiet=True, **kw))

    def test_link_to_its_source_is_replaced_without_backup_or_prompt(self):
        self.dest.symlink_to(self.source)
        before = self.source.read_text(encoding="utf-8")
        with mock.patch.object(lm, "prompt_overwrite", side_effect=AssertionError("prompted")):
            self.assertEqual(self.run_one(dry_run=True), (True, ["would"]))
            self.assertTrue(self.dest.is_symlink())
            self.assertEqual(self.run_one(interactive=False), (True, ["generated"]))
        self.assertFalse(self.dest.is_symlink())
        self.assertTrue(self.dest.read_text(encoding="utf-8").startswith(lm.GENERATED_MARK))
        self.assertEqual(self.source.read_text(encoding="utf-8"), before)  # not written through the link
        self.assertEqual([p.name for p in self.home.iterdir()], [".gitconfig"])

    def test_link_to_its_source_is_replaced_even_without_backups(self):
        self.dest.symlink_to(self.source)
        self.assertEqual(self.run_one(backup=False, interactive=False), (True, ["generated"]))
        self.assertFalse(self.dest.is_symlink())
        self.assertNotIn("Generated", self.source.read_text(encoding="utf-8"))

    def test_link_elsewhere_is_not_silently_replaced(self):
        other = self.home / "other-gitconfig"
        other.write_text("[user]\n\tname = x\n", encoding="utf-8")
        self.dest.symlink_to(other)
        with mock.patch.object(lm, "prompt_overwrite", side_effect=AssertionError("prompted")):
            self.assertEqual(self.run_one(interactive=False), (False, ["fail"]))
        self.assertTrue(self.dest.is_symlink())
        self.assertEqual(self.run_one(overwrite_all=True), (True, ["backup", "generated"]))
        self.assertEqual(other.read_text(encoding="utf-8"), "[user]\n\tname = x\n")
        self.assertEqual(len(list(self.home.glob(".gitconfig.bak-*"))), 1)


class VscodeFiles(Fixture):
    names = ("settings.json", "keybindings.json", "chatLanguageModels.json")

    def user_dir(self):
        return self.home / "AppData" / "Roaming" / "Code" / "User"

    @unittest.skipUnless(CAN_SYMLINK, "symlinks cannot be created here")
    def test_files_are_current_through_a_linked_user_folder(self):
        user = self.user_dir()
        user.parent.mkdir(parents=True)
        user.symlink_to(self.repo / "editor" / "vscode", target_is_directory=True)
        with mock.patch.object(lm, "sys", mock.Mock(platform="win32")):
            for name in self.names:
                dest = lm.resolve_dest(lm.LINKS[f"editor/vscode/{name}"])
                self.assertEqual(dest, user / name)
                self.assertEqual(
                    self.reported(lm.link_one, self.repo / "editor" / "vscode" / name, dest,
                                  lm.Options(quiet=True)),
                    (True, ["current"]))

    def test_plain_user_folder_keeps_its_own_state(self):
        user = self.user_dir()
        (user / "globalStorage").mkdir(parents=True)
        origin = self.repo / "editor" / "vscode" / "settings.json"
        ok, levels = self.reported(lm.link_one, origin, user / "settings.json",
                                   lm.Options(quiet=True, overwrite_all=True, hardlinks=True))
        self.assertTrue(ok)
        self.assertIn(levels, (["linked"],))
        self.assertTrue((user / "globalStorage").is_dir())
        self.assertTrue(os.path.samefile(origin, user / "settings.json"))

    def test_the_whole_folder_is_no_longer_linked(self):
        self.assertNotIn("editor/vscode", lm.LINKS)


class MissingEmailWarning(Fixture):
    def warned(self):
        return self.reported(lm.warn_without_email, lm.Options())[1]

    def test_warns_when_no_source_sets_an_email(self):
        (self.repo / "git" / "gitconfig").write_text("[user]\n\tname = x\n\tuseConfigOnly = true\n", encoding="utf-8")
        self.assertEqual(self.warned(), ["warn"])
        (self.home / ".gitconfig.local").write_text("# email = commented@example.invalid\n[core]\n\temail = x\n",
                                                    encoding="utf-8")
        self.assertEqual(self.warned(), ["warn"])

    def test_silent_when_the_local_file_sets_it(self):
        (self.home / ".gitconfig.local").write_text("[user]\n\temail = t@example.invalid\n", encoding="utf-8")
        self.assertEqual(self.warned(), [])

    def test_silent_when_the_shared_file_sets_it(self):
        (self.repo / "git" / "gitconfig").write_text("[user]\n\temail = t@example.invalid\n", encoding="utf-8")
        self.assertEqual(self.warned(), [])

    def test_an_empty_email_still_warns(self):
        (self.home / ".gitconfig.local").write_text("[user]\n\temail =\n", encoding="utf-8")
        self.assertEqual(self.warned(), ["warn"])

    def test_silent_without_git(self):
        with mock.patch.object(lm.subprocess, "run", side_effect=FileNotFoundError("git")):
            self.assertEqual(self.warned(), [])


class Wsl(unittest.TestCase):
    def detect(self, platform="linux", env=None, osrelease=None):
        def read_text(path, *args, **kwargs):
            if osrelease is None:
                raise FileNotFoundError(path)
            return osrelease
        with (
            mock.patch.object(lm.sys, "platform", platform),
            mock.patch.dict(os.environ, env or {}, clear=True),
            mock.patch.object(pathlib.Path, "read_text", read_text),
        ):
            return lm.is_wsl()

    def test_detected_through_the_distro_variable(self):
        self.assertTrue(self.detect(env={"WSL_DISTRO_NAME": "archlinux"}))

    def test_detected_through_the_kernel_release_without_the_variable(self):
        self.assertTrue(self.detect(osrelease="6.6.87.2-microsoft-standard-WSL2\n"))

    def test_plain_linux_is_not_wsl(self):
        self.assertFalse(self.detect(osrelease="6.12.1-arch1-1\n"))

    def test_unreadable_kernel_release_is_not_wsl(self):
        self.assertFalse(self.detect())

    def test_windows_is_never_wsl(self):
        self.assertFalse(self.detect(platform="win32", env={"WSL_DISTRO_NAME": "archlinux"}))

    def run_main(self, wsl):
        linked, reports = [], []
        with (
            mock.patch.object(lm, "is_wsl", return_value=wsl),
            mock.patch.object(lm, "parse_args", return_value=(False, lm.Options(quiet=True))),
            mock.patch.object(lm, "resolve_dest", return_value=pathlib.Path("dest")),
            mock.patch.object(lm, "link_one", lambda origin, dest, opts: linked.append(origin) or True),
            mock.patch.object(lm, "generate_one", return_value=True),
            mock.patch.object(lm, "warn_without_email"),
            mock.patch.object(lm, "report", lambda level, msg, opts: reports.append((level, msg))),
        ):
            self.assertEqual(lm.main(), 0)
        return {p.relative_to(lm.REPO_DIR).as_posix() for p in linked}, reports

    def test_gui_only_entries_are_skipped_in_wsl(self):
        linked, reports = self.run_main(wsl=True)
        self.assertEqual(linked, set(lm.LINKS) - lm.GUI_ONLY)
        self.assertEqual(sorted(msg.split(":")[0] for level, msg in reports if level == "skip"), sorted(lm.GUI_ONLY))

    def test_gui_only_entries_are_linked_outside_wsl(self):
        linked, reports = self.run_main(wsl=False)
        self.assertEqual(linked, set(lm.LINKS))
        self.assertEqual(reports, [])

    def test_gui_only_names_real_entries(self):
        self.assertLessEqual(lm.GUI_ONLY, set(lm.LINKS))


if __name__ == "__main__":
    unittest.main()
