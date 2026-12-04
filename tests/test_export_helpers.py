"""tools/export-helpers.py: the AI helpers of the adapters for the other Maprisma apps (data/helpers.json)."""
import importlib.util
import json
import re
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import adapter_data  # noqa: E402

_spec = importlib.util.spec_from_file_location('export_helpers', ROOT / 'tools/export-helpers.py')
export_helpers = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(export_helpers)


class ExportHelpersTest(unittest.TestCase):
    def test_the_committed_file_is_up_to_date(self):
        result = subprocess.run([sys.executable, '-I', str(ROOT / 'tools/export-helpers.py'), '--check'],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_the_file_has_the_format_callers_read(self):
        content = json.loads((ROOT / 'data/helpers.json').read_text())
        self.assertEqual(set(content), {'version', 'helpers'})
        self.assertIsInstance(content['version'], int)
        self.assertGreaterEqual(content['version'], 5)    # newer than maprisma-kit 0.3.4's catalog (4)
        for entry in content['helpers']:
            with self.subTest(helper=entry['id']):
                self.assertEqual(set(entry), {'id', 'name', 'command', 'ask', 'task', 'verified'})
                self.assertTrue(entry['ask'] or entry['task'])
                self.assertIsInstance(entry['verified'], bool)
                if entry['ask']:
                    self.assertEqual(set(entry['ask']), {'argv', 'stdin'})
                    self.assertEqual(entry['ask']['argv'][0], entry['command'])
                    # never a prompt in argv: other local accounts read /proc/<pid>/cmdline
                    self.assertIs(entry['ask']['stdin'], True)      # maprisma-kit 0.3.4 accepts only true
                    self.assertNotIn('{effort}', entry['ask']['argv'])
                    self.assertFalse([a for a in entry['ask']['argv'] if re.search(r'\{[a-z_]+\}', a)])
                if entry['task']:
                    self.assertEqual(set(entry['task']), {'argv'})
                    self.assertEqual(entry['task']['argv'][0], entry['command'])
                    self.assertEqual(sum(a in ('{prompt_file}', '{prompt_file_instruction}')
                                         for a in entry['task']['argv']), 1)
                    self.assertFalse([a for a in entry['task']['argv'] if re.search(r'\{[a-z_]+\}', a)
                                      and a not in ('{prompt_file}', '{prompt_file_instruction}')])

    def test_every_adapter_with_an_ask_or_a_task_is_a_helper_in_preference_order(self):
        ids = [entry['id'] for entry in export_helpers.helpers()]
        able = sorted(path.stem for path in adapter_data.ADAPTERS.glob('*.toml')
                      if {'ask', 'task'} & set(tomllib.loads(path.read_text())))
        self.assertEqual(sorted(ids), able)
        first = [c for c in export_helpers.PREFERRED if c in ids]
        self.assertEqual(ids[:len(first)], first)
        self.assertEqual(ids[len(first):], sorted(ids[len(first):]))
        self.assertEqual(ids[:2], ['claude', 'codex'])

    def test_the_known_entries(self):
        found = {entry['id']: entry for entry in export_helpers.helpers()}
        claude = found['claude']
        self.assertEqual(claude['task'], {'argv': ['claude', '{prompt_file_instruction}']})
        self.assertEqual(claude['ask']['argv'][:2], ['claude', '-p'])
        self.assertIs(claude['ask']['stdin'], True)
        self.assertIs(found['agy']['ask']['stdin'], True)
        self.assertIn('--input-format', found['agy']['ask']['argv'])
        self.assertIsNone(found['cursor-agent']['ask'])  # its prompt waits in a file: Maprisma's own
        self.assertNotIn('grok', found)                  # no stdin, no file it could read: no ask
        self.assertIs(claude['verified'], True)
        self.assertIsNone(found['opencode']['ask'])     # helper = false: its shell is not switched off
        self.assertIsNotNone(found['opencode']['task'])
        self.assertNotIn('crush', found)
        hermes = found['hermes']['ask']['argv']         # Thinking time left out: the agent's default
        self.assertEqual(hermes[0], 'hermes')
        self.assertNotIn('{effort}', hermes)

    def test_entries_and_version(self):
        def entry(text):
            return export_helpers.helper('x', tomllib.loads('command = "x"\nname = "X"\n' + text))
        self.assertIsNone(entry(''))
        self.assertEqual(entry('[task]\nargv = ["x", "{prompt_file_instruction}"]\nverified = false\n'),
                         {'id': 'x', 'name': 'X', 'command': 'x', 'ask': None,
                          'task': {'argv': ['x', '{prompt_file_instruction}']}, 'verified': False})
        self.assertEqual(entry('[ask]\nargv = ["x", "{effort}", "-p"]\nstdin = true\n')['ask'],
                         {'argv': ['x', '-p'], 'stdin': True})
        self.assertEqual(entry('[ask]\nargv = ["x", "--input-format", "stream-json"]\nstdin = "agy-stream-json"\n')['ask'],
                         {'argv': ['x', '--input-format', 'stream-json'], 'stdin': True})
        self.assertIsNone(entry('[ask]\nargv = ["x", "{prompt_file_instruction}"]\n'))
        for bad in ('[task]\nargv = ["sh", "-c", "{prompt_file}"]\n', '[task]\nargv = ["x"]\n',
                    '[task]\nargv = ["x", "{prompt}"]\n', '[ask]\nargv = ["x", "{prompt}"]\nstdin = true\n',
                    '[ask]\nargv = ["x", "--q={prompt_file}"]\n'):
            with self.subTest(bad=bad), self.assertRaises(export_helpers.ExportError):
                entry(bad)
        helpers = [{'id': 'x'}]
        self.assertEqual(export_helpers.export(None, helpers), {'version': 5, 'helpers': helpers})
        self.assertEqual(export_helpers.export({'version': 6, 'helpers': helpers}, helpers)['version'], 6)
        self.assertEqual(export_helpers.export({'version': 6, 'helpers': []}, helpers)['version'], 7)
        self.assertEqual(export_helpers.export({'version': 3, 'helpers': []}, helpers)['version'], 5)

    def test_an_unverified_entry_is_exported_but_not_used_by_the_app(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'claude.toml'
            text = (ROOT / 'adapters/claude.toml').read_text().replace(
                'argv = ["claude", "{prompt_file_instruction}"]\n',
                'argv = ["claude", "{prompt_file_instruction}"]\nverified = false\n', 1)
            self.assertIn('verified = false', text)
            path.write_text(text)
            harness = adapter_data.load(path)
            self.assertEqual(harness.task, ())
            self.assertTrue(harness.ask)
            self.assertIs(export_helpers.helper('claude', tomllib.loads(text))['verified'], False)


if __name__ == '__main__':
    unittest.main()
