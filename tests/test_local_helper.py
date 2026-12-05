import sys
import types
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import local_helper  # noqa: E402

GB = 1024 ** 3


def runtime(models, key="llamacpp", name="llama.cpp", address="127.0.0.1:8080"):
    return types.SimpleNamespace(key=key, name=name, installed=True, address=address, models=models)


class LocalHelperTest(unittest.TestCase):
    def found(self, sizes, **rt):
        return local_helper.candidates([runtime(list(sizes), **rt)], size_of=lambda _rt, name: sizes[name])

    def test_speech_embedding_and_cloud_models_are_left_out(self):
        found = self.found({"qwen3-tts-0.6b": 1 * GB, "nomic-embed-text": 1 * GB, "gemma-4-12B": 7 * GB,
                            "gpt-oss:120b-cloud": 0, "kimi:cloud": 0, "bad name": 1 * GB})
        self.assertEqual([c.model for c in found], ["gemma-4-12B"])
        self.assertEqual(found[0].port, 8080)

    def test_only_model_servers_on_the_helper_ports(self):
        self.assertEqual(self.found({"m": GB}, key="vllm", name="vLLM", address="127.0.0.1:8000"), [])
        self.assertEqual([c.port for c in self.found({"m": GB}, key="ollama", name="Ollama", address="")],
                         [11434])

    def test_the_largest_model_that_fits_is_suggested(self):
        found = self.found({"small": 3 * GB, "big": 17 * GB, "huge": 40 * GB, "tiny": 1 * GB})
        self.assertEqual(local_helper.suggest(found, 24 * GB).model, "big")
        self.assertIsNone(local_helper.suggest(self.found({"huge": 40 * GB}), 24 * GB))

    def test_only_a_confirmed_helper_is_used_and_agent_helpers_are_void(self):
        found = self.found({"big": 17 * GB})
        self.assertIsNone(local_helper.chosen(found, {}))
        self.assertEqual(local_helper.chosen(found, {"runtime": "llamacpp", "port": 8080, "model": "big"}), found[0])
        self.assertIsNone(local_helper.chosen(found, {"runtime": "llamacpp", "port": 8080, "model": "gone"}))
        self.assertIsNone(local_helper.chosen(found, {"agent": "pi", "provider": "llama-local", "model": "big"}))

    def test_consent_names_server_port_and_model(self):
        one = local_helper.Candidate("ollama", "Ollama", 11434, "qwen3:30b")
        self.assertTrue(local_helper.consent_id(one).startswith("local-server-v3:"))
        self.assertNotEqual(local_helper.consent_id(one),
                            local_helper.consent_id(local_helper.Candidate("ollama", "Ollama", 8080, "qwen3:30b")))
        self.assertEqual(local_helper.label(one), "Ollama at 127.0.0.1:11434 · qwen3:30b")


if __name__ == "__main__":
    unittest.main()
