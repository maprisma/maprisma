import json
import sys
import tempfile
import os
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import isolate  # noqa: E402
import agent_profiles  # noqa: E402
import ai_helper  # noqa: E402
import plugin_ai  # noqa: E402


class AiHelperTest(unittest.TestCase):
    """The app's side of plugin_ai (its own tests are in ~/Projects/omarchy-plugin-ai): which agent,
    from the app's adapters and Settings, and its runs in the shared log under the app's name."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        isolate.desktop_in(self, self.home)
        patcher = mock.patch.object(agent_profiles, "WORK_DIR", self.home / "work")
        patcher.start()
        self.addCleanup(patcher.stop)
        which = mock.patch("shutil.which", lambda name: f"/usr/bin/{name}")
        which.start()
        self.addCleanup(which.stop)

    def tearDown(self):
        self.tmp.cleanup()

    def test_chosen_agent_from_settings_else_the_first(self):
        with mock.patch("ai_core.setting", lambda key: "codex" if key == "ai_checks_agent" else None):
            self.assertEqual(ai_helper.chosen({"claude", "codex"}), "codex")
            self.assertEqual(ai_helper.in_order({"claude", "codex"}), ["codex", "claude"])
            self.assertEqual(ai_helper.chosen({"claude"}), "claude")
        self.assertIsNone(ai_helper.chosen(set()))

    def test_look_up_goes_into_the_shared_log_under_the_apps_name(self):
        def run(argv, **_kw):
            return json.dumps({"type": "result", "result": "ok", "usage": {"input_tokens": 10,
                                                                           "output_tokens": 5}}).encode(), True
        self.assertEqual(ai_helper.look_up("claude", "mcp-updates", "PROMPT", {}, run=run,
                                           result_of=lambda a: "2 updates found"), "ok")
        last = plugin_ai.runs()[-1]
        self.assertTrue(str(plugin_ai.log_file()).startswith(str(self.home)))
        self.assertEqual((last["plugin"], last["task"], last["result"]), (ai_helper.plugin_id(), "mcp-updates",
                                                                          "2 updates found"))
        self.assertEqual(ai_helper.totals("claude").tokens, 15)

    def test_who_pays(self):
        import types
        access = {"claude": types.SimpleNamespace(env=("ANTHROPIC_API_KEY",))}
        with mock.patch("agent_status.access_table", lambda: access), \
                mock.patch("agent_details.details_for", lambda c: types.SimpleNamespace(plan="Max 5x" if c == "claude" else "")):
            self.assertEqual(ai_helper.billing("claude", {}), ("plan", "Max 5x"))
            self.assertEqual(ai_helper.billing("claude", {"ANTHROPIC_API_KEY": "sk-x"}), ("key", ""))   # the key wins
            self.assertEqual(ai_helper.billing("codex", {}), ("unknown", ""))

    def test_task_argv_points_to_the_task_file_not_the_prompt(self):
        argv = ai_helper.task_argv("claude", "do; rm -rf x")
        self.assertEqual((argv[0], argv[1:4], argv[-1]),
                         ("/usr/bin/claude", ["--permission-mode", "manual", "--strict-mcp-config"],
                          ai_helper.task_instruction("do; rm -rf x")))
        # Other accounts can read command lines: the task itself is not on it.
        self.assertFalse(any("rm -rf" in a for a in argv))
        self.assertIsNone(ai_helper.task_argv("pi", "x"))         # no task fact

    def test_the_task_file_is_private(self):
        import stat
        import tempfile
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, {"XDG_CACHE_HOME": tmp}):
            ai_helper.write_task_prompt("secret\x00 task")
            path = ai_helper.task_prompt_path("secret\x00 task")
            self.assertTrue(str(path).startswith(tmp + "/maprisma/tasks/"))
            self.assertEqual(path.read_text(), "secret task")
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(path.parent.stat().st_mode), 0o700)
            self.assertIn(str(path), ai_helper.task_instruction("secret\x00 task"))

    def test_write_task_prompt_pins_dir_refuses_links_and_prunes_old_files(self):
        import stat
        import time
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, {"XDG_CACHE_HOME": tmp}):
            elsewhere = Path(tmp) / "elsewhere"
            elsewhere.mkdir()
            os.chmod(elsewhere, 0o755)
            cache = Path(tmp) / "maprisma"
            cache.mkdir()
            (cache / "tasks").symlink_to(elsewhere)
            with self.assertRaises((OSError, ValueError)):
                ai_helper.write_task_prompt("secret")
            # Symlink target must never be chmodded or written into.
            self.assertEqual(stat.S_IMODE(elsewhere.stat().st_mode), 0o755)
            self.assertEqual(list(elsewhere.iterdir()), [])

            # Replace with a real tasks dir: symlink at target file is replaced, not followed.
            (cache / "tasks").unlink()
            tasks_dir = cache / "tasks"
            tasks_dir.mkdir()
            victim = elsewhere / "victim.txt"
            victim.write_text("keep")
            target = ai_helper.task_prompt_path("real task")
            target.symlink_to(victim)
            # Also seed an old regular .md file and an old symlink .md file.
            stale = tasks_dir / "stale.md"
            stale.write_text("old")
            old_t = time.time() - 48 * 3600
            os.utime(stale, (old_t, old_t))
            stale_link = tasks_dir / "linked.md"
            stale_link.symlink_to(victim)
            ai_helper.write_task_prompt("real task")
            self.assertEqual(victim.read_text(), "keep")
            self.assertFalse(target.is_symlink())
            self.assertEqual(target.read_text(), "real task")
            self.assertFalse(stale.exists())
            self.assertTrue(stale_link.is_symlink())

            # Foreign owner on tasks folder is refused.
            real_fstat = os.fstat
            def fake_fstat(fd):
                st = real_fstat(fd)
                if stat.S_ISDIR(st.st_mode):
                    return os.stat_result((st.st_mode, st.st_ino, st.st_dev, st.st_nlink,
                                           st.st_uid + 1, st.st_gid, st.st_size,
                                           st.st_atime, st.st_mtime, st.st_ctime))
                return st
            with mock.patch("os.fstat", side_effect=fake_fstat):
                with self.assertRaises((OSError, ValueError)):
                    ai_helper.write_task_prompt("foreign")


if __name__ == "__main__":
    unittest.main()
