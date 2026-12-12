import os
import re
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import ai_core  # noqa: E402
import install_ctl as ic  # noqa: E402


class InstallTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.addCleanup(self.tmp.cleanup)
        for name, value in (("HOME", self.home), ("BIN_DIR", self.home / ".local/bin"),
                            ("UNIT_DIR", self.home / ".config/systemd/user")):
            patcher = mock.patch.object(ic, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.calls = []
        patcher = mock.patch.object(ic, "_systemctl", lambda *a: (self.calls.append(a), (True, ""))[1])
        patcher.start()
        self.addCleanup(patcher.stop)
        patcher = mock.patch.object(ai_core, "settings_file", return_value=self.home / "settings.json")
        patcher.start()
        self.addCleanup(patcher.stop)
        self.ollama = ic.Ollama()
        self.ollama.env_file = self.home / ".config/ollama/server.env"

    def fake_release(self):
        """A local tar.zst... as .tgz with bin/ollama, served by a fake download."""
        src = self.home / "src"
        (src / "bin").mkdir(parents=True, exist_ok=True)
        (src / "bin/ollama").write_text("#!/bin/sh\n")
        archive = self.home / "ollama-linux-amd64.tgz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(src / "bin", arcname="bin")
        return ic.Release("v9.9.9", [("ollama-linux-amd64.tgz", "https://example.invalid/x", archive.stat().st_size)],
                          {"ollama-linux-amd64.tgz": ic.sha256_of(archive)}), archive

    def install(self, folder, models):
        release, archive = self.fake_release()

        def fake_download(url, target, size, progress, cancelled, done_before=0, total=0, sha256=""):
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read_bytes())

        with mock.patch.object(ic, "download", fake_download):
            self.ollama.install(folder, models, True, False, ic.Gpu("amd", index=0, count=2), release,
                                lambda *a: None, lambda: False)

    def test_install_layout_env_and_service(self):
        folder, models = self.home / "ai/ollama", self.home / "ai/Models"
        self.install(folder, models)
        self.assertEqual(os.readlink(folder / "current"), "v9.9.9")
        self.assertEqual(Path(os.readlink(self.home / ".local/bin/ollama")), folder / "current/bin/ollama")
        self.assertEqual(self.ollama.installed_folder(), folder)
        env = ic.read_env(self.ollama.env_file)
        self.assertEqual((env["OLLAMA_MODELS"], env["HIP_VISIBLE_DEVICES"]), (str(models), "0"))
        unit = (self.home / ".config/systemd/user/ollama.service").read_text()
        self.assertIn(f'ExecStart="{self.home}/.local/bin/ollama" serve', unit)
        self.assertIn(("enable", "ollama.service"), self.calls)
        self.assertFalse((folder / "downloads").exists())

    def test_change_models_folder_keeps_other_lines(self):
        self.install(self.home / "o", self.home / "m1")
        self.ollama.set_models_folder(self.home / "m2")
        env = ic.read_env(self.ollama.env_file)
        self.assertEqual(env["OLLAMA_MODELS"], str(self.home / "m2"))
        self.assertEqual(env["OLLAMA_HOST"], "127.0.0.1:11434")

    def test_uninstall_keeps_models_even_inside(self):
        folder = self.home / "o"
        self.install(folder, folder / "models")
        (folder / "models/blob").write_text("x")
        self.ollama.uninstall()
        self.assertTrue((folder / "models/blob").exists())
        self.assertFalse((folder / "v9.9.9").exists())
        self.assertFalse((self.home / ".local/bin/ollama").exists())
        self.assertFalse(self.ollama.env_file.exists())

    def test_install_refuses_a_folder_with_other_things(self):
        folder = self.home / "Applications"
        (folder / "SomeApp").mkdir(parents=True)
        with self.assertRaises(RuntimeError):
            self.install(folder, self.home / "m")
        self.assertTrue((folder / "SomeApp").exists())
        self.assertFalse((folder / ic.MARKER).exists())

    def test_reinstall_next_to_the_kept_models(self):
        folder = self.home / "o"
        self.install(folder, folder / "models")
        (folder / "models/blob").write_text("x")
        self.ollama.uninstall()
        self.install(folder, folder / "models")
        self.assertEqual(self.ollama.versions(folder), ["v9.9.9"])

    def test_cleanup_touches_only_what_it_installed(self):
        folder = self.home / "o"
        self.install(folder, self.home / "m")
        (folder / "notes").mkdir()                     # put there by hand after the install
        (folder / "notes/keep.txt").write_text("x")
        (folder / "v0.0.1-hand").mkdir()
        self.assertEqual(self.ollama.versions(folder), ["v9.9.9"])
        self.ollama.uninstall()
        self.assertTrue((folder / "notes/keep.txt").exists())
        self.assertTrue((folder / "v0.0.1-hand").exists())
        self.assertFalse((folder / "v9.9.9").exists())
        self.assertFalse((folder / ic.MARKER).exists())

    def test_install_never_replaces_the_model_folder_or_a_foreign_version(self):
        folder = self.home / "o"
        with self.assertRaises(RuntimeError):
            self.install(folder, folder / "v9.9.9/models")      # the version folder it would replace
        self.assertFalse((self.home / ".local/bin/ollama").exists())
        other = self.home / "p"
        (other).mkdir()
        self.install(other, self.home / "m")
        mark = (other / ic.MARKER).read_text()
        (other / ic.MARKER).write_text(mark.replace('"v9.9.9"', '"v0"'))   # v9.9.9 no longer recorded
        with self.assertRaises(RuntimeError):
            self.install(other, self.home / "m")
        self.assertTrue((other / "v9.9.9/bin/ollama").exists())

    def test_an_old_marker_keeps_its_versions_after_an_update(self):
        folder = self.home / "o"
        self.install(folder, self.home / "m")
        (folder / ic.MARKER).write_text('{"runtime": "ollama"}\n')
        self.ollama.record_version(folder, "v10.0.0")
        self.assertIn("v9.9.9", ic.json.loads((folder / ic.MARKER).read_text())["versions"])

    def test_a_linked_download_folder_is_refused_before_downloading(self):
        folder = self.home / "o"
        self.install(folder, self.home / "m")
        cache = self.home / "cache"
        cache.mkdir()
        (folder / "downloads").symlink_to(cache)
        with self.assertRaises(RuntimeError):
            self.install(folder, self.home / "m")
        self.assertEqual(list(cache.iterdir()), [])

    def test_old_marker_without_a_list(self):
        folder = self.home / "o"
        self.install(folder, self.home / "m")
        (folder / ic.MARKER).write_text('{"runtime": "ollama"}\n')
        (folder / "photos").mkdir()
        self.assertEqual(self.ollama.versions(folder), ["v9.9.9"])

    def test_reinstall_offers_the_earlier_model_folder(self):
        root = self.home / "Models"
        (root / "ollama/blobs").mkdir(parents=True)
        llama = mock.Mock(models_dir=str(root / "llama.cpp-router"))
        # Reorganize's <root>/ollama comes first, before the shared root.
        self.assertEqual(ic.models_suggestions([llama], None, "ollama")[:2], [root / "ollama", root])
        self.assertEqual(ic.models_suggestions([llama], None, "vllm")[0], root)
        self.install(self.home / "o", self.home / "kept")
        self.ollama.uninstall()
        self.assertEqual(ic.models_suggestions([llama], None, "ollama")[0], self.home / "kept")

    def test_hand_install_is_not_touched(self):
        (self.home / ".local/bin").mkdir(parents=True)
        (self.home / ".local/bin/ollama").symlink_to("/opt/elsewhere/bin/ollama")
        self.assertIsNone(self.ollama.installed_folder())
        with self.assertRaises(RuntimeError):
            self.ollama.uninstall()

    def test_check_folder(self):
        for bad in ("", "relative/path", "/usr/local/x", "/etc/x", "/", "a\nb"):
            with self.assertRaises(ValueError):
                ic.check_folder(bad)
        self.assertEqual(ic.check_folder(str(self.home / "x")), self.home / "x")

    def test_models_root(self):
        self.assertEqual(ic._models_root(Path("/mnt/ai/Models/llama.cpp-router")), Path("/mnt/ai/Models"))


class DeclaredInstallTest(unittest.TestCase):
    """ic.Declared: an install an add-on describes as data (harnesses.Download)."""

    def spec(self, **changes):
        from harnesses import Download
        base = dict(repo="acme/llm", assets=(("vulkan", r"llm-.*-vulkan-x64\.tar\.gz"), ("cpu", r"llm-.*-cpu-x64\.tar\.gz")),
                    binary="bin/llm-server", command="llm-server", gpu_builds=(("amd", "vulkan"),),
                    service=("{binary}", "--host", "{host}", "--port", "{port}", "--models", "{models}"),
                    address="127.0.0.1:8090", env=(("LLM_MODELS", "{models}"),), models_env="LLM_MODELS")
        base.update(changes)
        return Download(**base)

    def test_bad_data_is_refused(self):
        for bad in (dict(repo="not a repo"), dict(binary="../../etc/passwd"), dict(binary="/usr/bin/x"),
                    dict(service=("{binary}", "$(rm -rf ~)")), dict(service=("{binary}", "{secret}")),
                    dict(env=(("lower", "x"),)), dict(address="0.0.0.0:80"), dict(assets=(("x", "("),)),
                    dict(models_env="OTHER")):
            with self.assertRaises((ValueError, re.error), msg=str(bad)):
                ic.check_download(self.spec(**bad))

    def test_release_build_and_checksum(self):
        from unittest import mock
        inst = ic.Declared("acme", "Acme LLM", self.spec(), True)
        releases = [{"tag_name": "nightly", "assets": []},
                    {"tag_name": "v2.0.0", "prerelease": True, "assets": []},
                    {"tag_name": "v1.4.0", "assets": [
                        {"name": "llm-1.4.0-cpu-x64.tar.gz", "browser_download_url": "https://x/c", "size": 5,
                         "digest": "sha256:" + "a" * 64},
                        {"name": "llm-1.4.0-vulkan-x64.tar.gz", "browser_download_url": "https://x/v", "size": 6,
                         "digest": "sha256:" + "b" * 64}]}]
        gpu = ic.Gpu(vendor="amd") if "vendor" in ic.Gpu.__dataclass_fields__ else mock.Mock(vendor="amd")
        with mock.patch.object(ic, "_curl_json_any", lambda url: releases):
            release = inst.latest(gpu)
        self.assertEqual(release.version, "v1.4.0-vulkan")
        self.assertEqual(release.assets, [("llm-1.4.0-vulkan-x64.tar.gz", "https://x/v", 6)])
        self.assertEqual(release.digests, {"llm-1.4.0-vulkan-x64.tar.gz": "b" * 64})

    def test_service_from_data(self):
        inst = ic.Declared("acme", "Acme LLM", self.spec(), True)
        unit = inst.unit_text(Path("/mnt/ai/Models"))
        self.assertIn("--host 127.0.0.1 --port 8090 --models /mnt/ai/Models", unit)
        self.assertIn("Description=Acme LLM (installed by Maprisma)", unit)
        self.assertEqual(inst.service, "acme-maprisma")
        self.assertIn("LLM_MODELS=/mnt/ai/Models", inst.env_text(Path("/mnt/ai/Models"), None))


if __name__ == "__main__":
    unittest.main()


    def test_sha512_checksums_are_checked_too(self):
        import hashlib
        path = self.home / "blob"
        path.write_bytes(b"antigravity")
        sha512 = hashlib.sha512(b"antigravity").hexdigest()
        self.assertEqual(ic.sha256_of(path, sha512), sha512)            # 128 digits: SHA-512
        self.assertEqual(ic.sha256_of(path), hashlib.sha256(b"antigravity").hexdigest())
        kept = ic.Release.from_json({"version": "v1", "assets": [["a.tar.gz", "https://x/a.tar.gz", 0]],
                                     "digests": {"a.tar.gz": sha512, "b": "z" * 128}})
        self.assertEqual(kept.digests, {"a.tar.gz": sha512})
        # A kept download is only reused when it matches its SHA-512; else it is downloaded again.
        src = self.home / "src"
        src.mkdir()
        (src / "antigravity").write_text("#!/bin/sh\necho 1.4.0\n")
        archive = self.home / "cli_linux_x64.tar.gz"
        import tarfile
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(src / "antigravity", arcname="antigravity")
        digest = hashlib.sha512(archive.read_bytes()).hexdigest()
        release = ic.Release("v1.4.0", [(archive.name, "https://storage.googleapis.com/x", 0)], {archive.name: digest})
        folder = self.home / "agy"
        (folder / "downloads").mkdir(parents=True)
        (folder / "downloads" / archive.name).write_bytes(archive.read_bytes())
        with mock.patch.object(ic, "download") as download:
            ic.Agy().install(folder, None, False, False, ic.Gpu(), release, lambda *a: None, lambda: False)
        download.assert_not_called()                                    # matched: kept
        self.assertEqual(Path(os.readlink(self.home / ".local/bin/agy")), folder / "current/antigravity")
        self.assertEqual(ic.Agy().current_version(), "v1.4.0")
        (folder / "downloads").mkdir()
        (folder / "downloads" / archive.name).write_bytes(b"tampered")

        def fake_download(url, target, size, progress, cancelled, done_before=0, total=0, sha256=""):
            self.assertEqual(sha256, digest)                            # handed on to be checked
            target.write_bytes(archive.read_bytes())

        with mock.patch.object(ic, "download", fake_download):
            ic.Agy().install(folder, None, False, False, ic.Gpu(), release, lambda *a: None, lambda: False)


class LlamaInstallTest(InstallTest):
    def test_llamacpp_flatten_env_unit_and_preset(self):
        inst = ic.LlamaCpp()
        inst.env_file = self.home / ".config/llama.cpp/server.env"
        src = self.home / "src2/llama-b1"
        src.mkdir(parents=True)
        (src / "llama-server").write_text("#!/bin/sh\n")
        archive = self.home / "llama.tgz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(src, arcname="llama-b1")
        release = ic.Release("b1-vulkan", [("llama.tgz", "https://example.invalid/l", archive.stat().st_size)],
                             {"llama.tgz": ic.sha256_of(archive)})

        def fake_download(url, target, size, progress, cancelled, done_before=0, total=0, sha256=""):
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read_bytes())

        with mock.patch.object(ic, "download", fake_download), \
                mock.patch.object(ic, "HOME", self.home):
            inst.install(self.home / "llama", self.home / "Models", False, False, ic.Gpu("amd", index=0, count=2),
                         release, lambda *a: None, lambda: False)
        self.assertTrue((self.home / "llama/b1-vulkan/llama-server").exists())
        self.assertEqual(inst.installed_folder(), self.home / "llama")
        self.assertEqual(ic.read_env(inst.env_file)["LLAMA_ARG_MODELS_DIR"], str(self.home / "Models"))
        unit = (self.home / ".config/systemd/user/llama-server.service").read_text()
        self.assertIn("--models-preset", unit)
        self.assertIn(ic.LlamaCpp.START_LIMIT_INTERVAL, unit)
        self.assertIn(ic.LlamaCpp.START_LIMIT_BURST, unit)
        self.assertIn(ic.LlamaCpp.EXEC_START_PRE, unit)

    def test_default_builds(self):
        llama = ic.LlamaCpp()
        self.assertEqual(llama.default_build(ic.Gpu("nvidia")), "cuda")
        self.assertEqual(llama.default_build(ic.Gpu("cpu")), "cpu")
        self.assertIn(llama.default_build(ic.Gpu("amd")), ("vulkan", "rocm"))

    def test_vllm_refuses_amd(self):
        with self.assertRaises(RuntimeError):
            ic.Vllm().latest(ic.Gpu("amd"))


class FakeCurl:
    """Stands in for curl: writes the given bytes (from -C's offset on) to its standard output,
    the staging file download() opened; it is never given a path to open."""
    def __init__(self, body: bytes):
        self.body = body
        self.argv = None

    def __call__(self, argv, stdout=None, **_kw):
        assert "-o" not in argv and "--output" not in argv
        self.argv = argv
        start = int(argv[argv.index("-C") + 1]) if "-C" in argv else 0
        os.write(stdout, self.body[start:])
        proc = mock.Mock(returncode=0)
        proc.poll.return_value = 0
        return proc


class IntegrityTest(unittest.TestCase):
    """Every downloaded program is bound to the SHA-256 its release lists before
    anything unpacks or runs it; without a checksum nothing is downloaded."""
    GOOD = b"genuine release bytes"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.addCleanup(self.tmp.cleanup)
        import hashlib
        self.digest = hashlib.sha256(self.GOOD).hexdigest()

    def fetch(self, body: bytes) -> Path:
        target = self.home / "downloads/app.AppImage"
        with mock.patch.object(ic.subprocess, "Popen", FakeCurl(body)):
            ic.download("https://example.invalid/app", target, len(self.GOOD), lambda *a: None, lambda: False,
                        sha256=self.digest)
        return target

    def test_matching_bytes_are_kept(self):
        self.assertEqual(self.fetch(self.GOOD).read_bytes(), self.GOOD)

    def test_substituted_same_size_download_is_refused(self):
        evil = b"x" * len(self.GOOD)
        with self.assertRaises(RuntimeError):
            self.fetch(evil)
        self.assertEqual(list((self.home / "downloads").iterdir()), [])   # neither the file nor the .part

    def test_planted_link_at_the_part_name_is_not_followed(self):
        downloads = self.home / "downloads"
        downloads.mkdir()
        victim = self.home / "victim.txt"
        victim.write_bytes(b"keep")
        (downloads / "app.AppImage.part").symlink_to(victim)
        with self.assertRaises(RuntimeError):
            self.fetch(self.GOOD)
        self.assertEqual(victim.read_bytes(), b"keep")
        self.assertFalse((downloads / "app.AppImage").exists())

    def test_part_file_with_a_second_name_is_not_resumed(self):
        downloads = self.home / "downloads"
        downloads.mkdir()
        other = self.home / "elsewhere"
        other.write_bytes(b"gen")
        os.link(other, downloads / "app.AppImage.part")
        with self.assertRaises(RuntimeError):
            self.fetch(self.GOOD)
        self.assertEqual(other.read_bytes(), b"gen")

    def test_own_part_file_resumes_at_its_size(self):
        downloads = self.home / "downloads"
        downloads.mkdir()
        (downloads / "app.AppImage.part").write_bytes(self.GOOD[:7])
        curl = FakeCurl(self.GOOD)
        target = downloads / "app.AppImage"
        with mock.patch.object(ic.subprocess, "Popen", curl):
            ic.download("https://example.invalid/app", target, len(self.GOOD), lambda *a: None, lambda: False,
                        sha256=self.digest)
        self.assertEqual(curl.argv[curl.argv.index("-C") + 1], "7")
        self.assertEqual(target.read_bytes(), self.GOOD)

    def test_planted_link_at_the_target_does_not_count_as_downloaded(self):
        link = self.home / "model.gguf"
        real = self.home / "someone-elses.gguf"
        real.write_bytes(b"x" * 10)
        link.symlink_to(real)
        self.assertFalse(ic.own_regular_file(link))
        plain = self.home / "mine.gguf"
        plain.write_bytes(b"x")
        self.assertTrue(ic.own_regular_file(plain))

    def test_github_asset_needs_a_sha256(self):
        asset = {"name": "Jan_1.0.0_amd64.AppImage", "browser_download_url": "https://github.com/x", "size": 5}
        for digest in (None, "", "md5:abc", "sha256:" + "0" * 63, "sha256:" + "G" * 64):
            with self.assertRaises(RuntimeError):
                ic.github_asset({**asset, "digest": digest})
        self.assertEqual(ic.github_asset({**asset, "digest": "sha256:" + self.digest})[3], self.digest)

    def test_jan_and_kobold_releases_carry_digests(self):
        jan = {"tag_name": "v1.0.0", "assets": [{"name": "Jan_1.0.0_amd64.AppImage", "size": 5,
                                                 "browser_download_url": "https://github.com/j",
                                                 "digest": "sha256:" + self.digest}]}
        with mock.patch.object(ic, "_curl_json", return_value=jan):
            release = ic.Jan().latest(ic.Gpu())
        self.assertEqual(release.digests, {"Jan_1.0.0_amd64.AppImage": self.digest})
        del jan["assets"][0]["digest"]
        with mock.patch.object(ic, "_curl_json", return_value=jan), self.assertRaises(RuntimeError):
            ic.Jan().latest(ic.Gpu())

    def test_install_without_digest_downloads_and_runs_nothing(self):
        release = ic.Release("v1.0.0", [("Jan_1.0.0_amd64.AppImage", "https://github.com/j", 5)])
        with mock.patch.object(ic, "download") as download, mock.patch.object(ic.ai_core, "read_bounded_output") as run, \
                self.assertRaises(RuntimeError):
            ic.Jan().install(self.home / "jan", self.home / "data", False, False, ic.Gpu(), release,
                             lambda *a: None, lambda: False)
        download.assert_not_called()
        run.assert_not_called()

    def agy_manifest(self, **change):
        good = {"version": "1.4.0", "sha512": "a" * 128,
                "url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.4.0-1/linux-x64/"
                       "cli_linux_x64.tar.gz"}
        return {**good, **change}

    def test_agy_takes_only_googles_checksummed_tarball(self):
        with mock.patch.object(ic, "_curl_json", return_value=self.agy_manifest()) as fetch, \
                mock.patch.object(ic.os, "uname", return_value=mock.Mock(machine="x86_64")):
            release = ic.Agy().latest(ic.Gpu())
        self.assertIn("/manifests/linux_amd64.json", fetch.call_args.args[0])
        self.assertEqual(release.version, "v1.4.0")
        self.assertEqual(release.digests, {"cli_linux_x64.tar.gz": "a" * 128})
        for bad in ({"sha512": ""}, {"sha512": "a" * 64}, {"sha512": "G" * 128}, {"version": "1.4"},
                    {"version": "1.4.0; rm -rf ~"}, {"url": "https://evil.example/antigravity-cli/x.tar.gz"},
                    {"url": "http://storage.googleapis.com/antigravity-public/antigravity-cli/x.tar.gz"},
                    {"url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/../x/x.tar.gz"},
                    {"url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1/x.zip"},
                    {"url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1/x y.tar.gz"}):
            with mock.patch.object(ic, "_curl_json", return_value=self.agy_manifest(**bad)), \
                    mock.patch.object(ic.os, "uname", return_value=mock.Mock(machine="x86_64")), \
                    self.assertRaises(RuntimeError, msg=bad):
                ic.Agy().latest(ic.Gpu())
        with mock.patch.object(ic.os, "uname", return_value=mock.Mock(machine="riscv64")), \
                mock.patch.object(ic, "_curl_json") as fetch, self.assertRaises(RuntimeError):
            ic.Agy().latest(ic.Gpu())
        fetch.assert_not_called()

    def test_lm_studio_and_bionic_are_not_installed_from_here(self):
        for inst in (ic.LmStudio(), ic.Bionic()):
            self.assertFalse(inst.can_install)
            with self.assertRaises(NotImplementedError):
                inst.latest(ic.Gpu())
            release = ic.Release("v1", [("a.AppImage", "https://installers.lmstudio.ai/a", 5)], {"a.AppImage": self.digest})
            with mock.patch.object(ic, "download") as download, self.assertRaises(RuntimeError):
                inst.install(self.home / inst.key, self.home / "m", False, False, ic.Gpu(), release,
                             lambda *a: None, lambda: False)
            download.assert_not_called()


class LlamaUnitMigrationTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.addCleanup(self.tmp.cleanup)
        self.units = self.home / ".config/systemd/user"
        self.units.mkdir(parents=True)
        self.unit = self.units / "llama-server.service"

    def test_adds_missing_lines_once_and_preserves_other_lines_and_dropin(self):
        old = (
            "[Unit]\n"
            "Description=llama.cpp model router (installed by AI Agents Map)\n"
            "After=network.target\n"
            "\n"
            "[Service]\n"
            "Type=exec\n"
            "EnvironmentFile=%h/.config/llama.cpp/server.env\n"
            "ExecStart=%h/.local/bin/llama-server --models-preset %h/.config/llama.cpp/models.ini --gpu-layers all --flash-attn on\n"
            "Restart=on-failure\n"
            "RestartSec=3\n"
            "KillMode=control-group\n"
            "\n"
            "[Install]\n"
            "WantedBy=default.target\n"
        )
        self.unit.write_text(old, encoding="utf-8")
        dropin_dir = self.units / "llama-server.service.d"
        dropin_dir.mkdir()
        dropin = dropin_dir / "shared-ai.conf"
        dropin_text = "[Service]\nEnvironment=LLAMA_ARG_MODELS_DIR=/mnt/Data/Ai/models\n"
        dropin.write_text(dropin_text, encoding="utf-8")

        reloads = []
        changed = ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append("daemon-reload"))
        self.assertTrue(changed)
        self.assertEqual(reloads, ["daemon-reload"])
        after = self.unit.read_text(encoding="utf-8")
        self.assertIn(ic.LlamaCpp.START_LIMIT_INTERVAL, after)
        self.assertIn(ic.LlamaCpp.START_LIMIT_BURST, after)
        self.assertIn(ic.LlamaCpp.EXEC_START_PRE, after)
        # AI Agents Map's own ExecStart flags and %h specifiers remain untouched.
        self.assertIn(
            "ExecStart=%h/.local/bin/llama-server --models-preset %h/.config/llama.cpp/models.ini --gpu-layers all --flash-attn on",
            after,
        )
        self.assertLess(after.index(ic.LlamaCpp.EXEC_START_PRE), after.index("ExecStart="))
        # Hand-written drop-in stays untouched.
        self.assertEqual(dropin.read_text(encoding="utf-8"), dropin_text)

        # Second run is a no-op (no write, no daemon-reload).
        changed_again = ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append("daemon-reload"))
        self.assertFalse(changed_again)
        self.assertEqual(reloads, ["daemon-reload"])
        self.assertEqual(self.unit.read_text(encoding="utf-8"), after)

    def test_owned_by_maprisma_or_asterism_and_partial_lines(self):
        for owner in ("Maprisma", "Asterism"):
            self.unit.write_text(
                f"[Unit]\nDescription=llama.cpp (installed by {owner})\nStartLimitIntervalSec=300\n\n"
                "[Service]\nExecStart=/usr/local/bin/llama-server\n",
                encoding="utf-8",
            )
            reloads = []
            self.assertTrue(ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append(1)))
            self.assertEqual(reloads, [1])
            text = self.unit.read_text(encoding="utf-8")
            # Existing custom StartLimitIntervalSec is kept, not duplicated.
            self.assertEqual(text.count("StartLimitInterval"), 1)
            self.assertIn("StartLimitIntervalSec=300", text)
            self.assertIn(ic.LlamaCpp.START_LIMIT_BURST, text)
            self.assertIn(ic.LlamaCpp.EXEC_START_PRE, text)

    def test_foreign_unit_and_symlink_untouched(self):
        foreign = (
            "[Unit]\nDescription=My custom llama-server\n\n"
            "[Service]\nExecStart=/usr/local/bin/llama-server --port 8080\n"
        )
        self.unit.write_text(foreign, encoding="utf-8")
        reloads = []
        self.assertFalse(ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append(1)))
        self.assertEqual(reloads, [])
        self.assertEqual(self.unit.read_text(encoding="utf-8"), foreign)

        # Symlink to an owned file is also never followed.
        target = self.home / "real.service"
        target_text = "[Unit]\nDescription=llama.cpp (installed by Maprisma)\n\n[Service]\nExecStart=/bin/true\n"
        target.write_text(target_text, encoding="utf-8")
        self.unit.unlink()
        self.unit.symlink_to(target)
        self.assertFalse(ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append(1)))
        self.assertEqual(reloads, [])
        self.assertEqual(target.read_text(encoding="utf-8"), target_text)

    def test_provider_start_does_not_migrate_ai_agents_map_unit(self):
        import provider_llamacpp
        import inventory

        old = (
            "[Unit]\nDescription=llama.cpp (installed by AI Agents Map)\nAfter=network.target\n\n"
            "[Service]\nExecStart=%h/.local/bin/llama-server --gpu-layers all\n"
        )
        self.unit.write_text(old, encoding="utf-8")
        rt = inventory.Runtime("llamacpp", "llama.cpp", installed=True, service="llama-server")
        calls = []

        def fake_run(argv):
            calls.append(argv)
            return True, ""

        with mock.patch.dict(os.environ, {"HOME": str(self.home)}), \
                mock.patch.object(ic, "_systemctl", side_effect=lambda *a: (calls.append(["systemctl", "--user", *a]) or True, "")), \
                mock.patch.object(provider_llamacpp.llm_engine, "_run", side_effect=fake_run):
            ok, _msg = provider_llamacpp.Engine().start(rt)
        self.assertTrue(ok)
        self.assertEqual(calls, [["systemctl", "--user", "start", "llama-server.service"]])
        self.assertEqual(self.unit.read_text(encoding="utf-8"), old)

    def test_start_limit_keys_anywhere_and_spacing(self):
        # Old StartLimitInterval in [Service] and spaced StartLimitBurst in [Install] count as present.
        src = (
            "[Unit]\nDescription=llama.cpp (installed by Maprisma)\nAfter=network.target\n\n"
            "[Service]\n  StartLimitInterval = 90\nExecStart=/usr/local/bin/llama-server\n\n"
            "[Install]\n  StartLimitBurst = 3\nWantedBy=default.target\n"
        )
        out = ic.patch_llama_unit_text(src)
        self.assertEqual(out.count("StartLimitInterval"), 1)
        self.assertEqual(out.count("StartLimitBurst"), 1)
        self.assertNotIn("StartLimitIntervalSec=120", out)
        self.assertNotIn("StartLimitBurst=5", out)
        self.assertIn(ic.LlamaCpp.EXEC_START_PRE, out)
        self.assertEqual(ic.patch_llama_unit_text(out), out)

        # Commented-out StartLimit lines do not count as present.
        commented = (
            "[Unit]\nDescription=llama.cpp (installed by Maprisma)\n"
            "# StartLimitIntervalSec=90\n; StartLimitBurst=3\n\n"
            "[Service]\nExecStart=/usr/local/bin/llama-server\n"
        )
        patched = ic.patch_llama_unit_text(commented)
        self.assertIn("StartLimitIntervalSec=120", patched)
        self.assertIn("StartLimitBurst=5", patched)

    def test_missing_unit_section_inserts_unit_after_leading_comments(self):
        src = (
            "# Owner header comment\n"
            "; Second comment\n\n"
            "[Service]\n"
            "Description=llama.cpp model router (installed by Maprisma)\n"
            "ExecStart=/usr/local/bin/llama-server\n"
        )
        out = ic.patch_llama_unit_text(src)
        expected = (
            "# Owner header comment\n"
            "; Second comment\n\n"
            "[Unit]\n"
            "StartLimitIntervalSec=120\n"
            "StartLimitBurst=5\n"
            "\n"
            "[Service]\n"
            "Description=llama.cpp model router (installed by Maprisma)\n"
            f"{ic.LlamaCpp.EXEC_START_PRE}\n"
            "ExecStart=/usr/local/bin/llama-server\n"
        )
        self.assertEqual(out, expected)
        self.assertEqual(ic.patch_llama_unit_text(out), out)

        # When both limits already exist in [Service], do not insert an empty [Unit].
        already = (
            "# Header\n"
            "[Service]\n"
            "Description=AI Agents Map connected local AI: llama.cpp\n"
            "StartLimitInterval=60\n"
            "StartLimitBurst=5\n"
            "ExecStart=%h/.local/bin/llama-server\n"
        )
        out2 = ic.patch_llama_unit_text(already)
        self.assertNotIn("[Unit]", out2)
        self.assertIn(ic.LlamaCpp.EXEC_START_PRE, out2)

    def test_ownership_rules_exact(self):
        owned_cases = [
            "[Unit]\nDescription=llama.cpp model router (installed by Maprisma)\n",
            "[Unit]\nDescription=llama.cpp (installed by Asterism)\n",
            "[Unit]\nDescription=llama.cpp (installed by AI Agents Map)\n",
            "[Unit]\nDescription=AI Agents Map connected local AI: llama.cpp\n",
            "[Unit]\r\nDescription=AI Agents Map connected local AI: llama.cpp\r\n",
        ]
        for text in owned_cases:
            self.assertTrue(ic.is_owned_unit(text), text)

        foreign_cases = [
            "[Unit]\nDescription=llama.cpp installed by Maprisma)\n",
            "[Unit]\nDescription=llama.cpp (installed by Maprisma\n",
            "[Unit]\nDescription=AI Agents Map connected local AI: llama.cpp extra\n",
            "[Unit]\n  Description=llama.cpp (installed by Maprisma)\n",
            "# Description=llama.cpp (installed by Maprisma)\n[Unit]\nDescription=custom\n",
            "# Written by Maprisma\n[Unit]\nDescription=custom\n",
            "[Unit]\nDescription=llama.cpp (installed by Someone Else)\n",
        ]
        for text in foreign_cases:
            self.assertFalse(ic.is_owned_unit(text), text)
            self.assertEqual(ic.patch_llama_unit_text(text), text)

    def test_preserves_crlf_line_endings(self):
        src = (
            "# Header comment\r\n\r\n"
            "[Unit]\r\n"
            "Description=AI Agents Map connected local AI: llama.cpp\r\n"
            "After=network.target\r\n\r\n"
            "[Service]\r\n"
            "ExecStart=%h/.local/bin/llama-server\r\n"
        )
        out = ic.patch_llama_unit_text(src)
        self.assertIn("StartLimitIntervalSec=120\r\n", out)
        self.assertIn("StartLimitBurst=5\r\n", out)
        self.assertIn(f"{ic.LlamaCpp.EXEC_START_PRE}\r\n", out)
        # Every LF must be preceded by CR.
        self.assertNotIn("\n", out.replace("\r\n", ""))
        self.assertEqual(ic.patch_llama_unit_text(out), out)

        # CRLF without trailing newline and inserting at EOF.
        no_eol = (
            "[Unit]\r\n"
            "Description=llama.cpp (installed by Maprisma)\r\n"
            "[Service]\r\n"
            "Type=exec"
        )
        out_no_eol = ic.patch_llama_unit_text(no_eol)
        self.assertNotIn("\n", out_no_eol.replace("\r\n", ""))
        self.assertTrue(out_no_eol.endswith(f"Type=exec\r\n{ic.LlamaCpp.EXEC_START_PRE}"))
        self.assertEqual(ic.patch_llama_unit_text(out_no_eol), out_no_eol)

    def test_provider_start_does_not_migrate_unit_silently(self):
        import provider_llamacpp
        import inventory

        old = (
            "[Unit]\nDescription=llama.cpp (installed by Maprisma)\n\n"
            "[Service]\nExecStart=/usr/local/bin/llama-server\n"
        )
        self.unit.write_text(old, encoding="utf-8")
        rt = inventory.Runtime("llamacpp", "llama.cpp", installed=True, service="llama-server")
        calls = []

        def fake_run(argv):
            calls.append(argv)
            return True, ""

        with mock.patch.dict(os.environ, {"HOME": str(self.home)}), \
                mock.patch.object(provider_llamacpp.llm_engine, "_run", side_effect=fake_run):
            ok, _msg = provider_llamacpp.Engine().start(rt)
        self.assertTrue(ok)
        self.assertEqual(calls, [["systemctl", "--user", "start", "llama-server.service"]])
        self.assertEqual(self.unit.read_text(encoding="utf-8"), old)

    def test_migrate_rejects_intervening_edit(self):
        old = (
            "[Unit]\nDescription=llama.cpp (installed by Maprisma)\n\n"
            "[Service]\nExecStart=/usr/local/bin/llama-server\n"
        )
        self.unit.write_text(old, encoding="utf-8")
        plan = ic.llama_unit_migration_plan(self.unit)
        self.assertIsNotNone(plan)
        edited = old + "# local edit\n"
        self.unit.write_text(edited, encoding="utf-8")
        reloads = []
        with self.assertRaises(RuntimeError):
            ic.migrate_llama_unit(self.unit, reload_fn=lambda: reloads.append(1), expected_old=plan[1])
        self.assertEqual(self.unit.read_text(encoding="utf-8"), edited)
        self.assertEqual(reloads, [])
