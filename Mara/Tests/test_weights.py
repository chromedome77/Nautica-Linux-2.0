import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard import weights

SMALL = "gemma4:12b"
LARGE = "gemma4:26b-a4b-it-qat"


class LocalWeights(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.store = Path(temp.name)
        self.blobs = self.store / "blobs"
        self.blobs.mkdir()
        self.ref = self.store / "manifests-v2/ollama.com/library/gemma4/12b"
        self.ref.parent.mkdir(parents=True)
        self.legacy = self.store / "manifests/registry.ollama.ai/library/gemma4/12b"
        self.legacy.parent.mkdir(parents=True)
        self.config = dict(model_family="gemma4", model_format="gguf")
        self.layer = self.put(b"GGUFxyz", weights.MODEL)
        self.extra = self.put(b"params", "application/vnd.ollama.image.params")
        self.manifest = dict(schemaVersion=2, layers=[self.layer, self.extra])
        self.build()

    def put(self, content, media="json"):
        raw = content if isinstance(content, bytes) else json.dumps(content).encode()
        digest = hashlib.sha256(raw).hexdigest()
        (self.blobs / ("sha256-" + digest)).write_bytes(raw)
        return dict(mediaType=media, digest="sha256:" + digest, size=len(raw))

    def path(self, item):
        return self.blobs / item["digest"].replace(":", "-")

    def build(self):
        self.manifest["config"] = self.put(self.config)
        self.variant = self.put(self.manifest)
        self.digest = self.variant["digest"][7:]
        self.index = self.put(dict(manifests=[self.variant]))
        self.ref.unlink(missing_ok=True)
        self.ref.symlink_to("../../../../blobs/" + self.path(self.index).name)
        self.legacy.write_bytes(self.path(self.variant).read_bytes())
        self.tag = dict(name=SMALL, model=SMALL, digest=self.digest)

    def verify(self, model=SMALL, tag=None):
        with patch.dict(weights.PINS, {SMALL: self.digest, LARGE: self.digest}):
            return weights.verified(model, {"models": [tag or self.tag]}, self.store)

    def test_v2_and_legacy(self):
        self.assertTrue(self.verify())
        self.ref.unlink()
        self.ref.symlink_to("../../../../blobs/" + self.path(self.variant).name)
        self.assertTrue(self.verify())
        self.ref.unlink()
        self.assertTrue(self.verify())
        self.legacy.write_bytes(self.legacy.read_bytes() + b" ")
        self.assertFalse(self.verify())

    def test_only_pinned_runners(self):
        self.assertEqual(set(weights.PINS), {SMALL, LARGE})
        self.assertTrue(weights.PINS[LARGE].startswith("2dd70431afed"))
        self.assertTrue(weights.PINS[SMALL].startswith("6114515d63c1"))
        self.assertFalse(weights.verified(SMALL, {"models": [self.tag]}, self.store))
        self.ref.rename(self.ref.with_name(LARGE.split(":")[1]))
        self.assertTrue(self.verify(LARGE, dict(name=LARGE, digest="sha256:" + self.digest)))
        self.assertFalse(self.verify("gemma4:other"))

    def test_remote_duplicate_or_conflicting_tags(self):
        for changes in [{"remote_host": "elsewhere"}, {"remote_model": "other"}, {"name": "other"},
                        {"model": "other"}, {"digest": self.digest[:12]}, {"digest": "f" * 64}]:
            self.assertFalse(self.verify(tag=dict(self.tag, **changes)))
        with patch.dict(weights.PINS, {SMALL: self.digest}):
            for tags in [None, {}, {"models": [self.tag, self.tag]}, {"models": [self.tag, None]}]:
                self.assertFalse(weights.verified(SMALL, tags, self.store))
        self.config["remote_host"] = "elsewhere"
        self.build()
        self.assertFalse(self.verify())

    def test_bad_v2_never_falls_back_to_good_legacy(self):
        for item in (self.index, self.variant):
            self.path(item).write_bytes(self.path(item).read_bytes() + b" ")
            self.assertFalse(self.verify())
            self.build()
        wrong = self.put(dict(manifests=[self.index]))
        self.ref.unlink()
        self.ref.symlink_to("../../../../blobs/" + self.path(wrong).name)
        self.assertFalse(self.verify())
        self.ref.unlink()
        self.ref.symlink_to(self.path(self.index))
        self.assertFalse(self.verify())

    def test_symlinks_or_writable_blobs(self):
        original = self.path(self.layer)
        moved = original.rename(self.store / "moved")
        original.symlink_to(moved)
        self.assertFalse(self.verify())
        original.unlink()
        moved.rename(original)
        original.chmod(0o666)
        self.assertFalse(self.verify())
        original.chmod(0o600)
        moved = self.blobs.rename(self.store / "moved")
        self.blobs.symlink_to(moved)
        self.assertFalse(self.verify())

    def test_weight_size_header_and_auxiliary_files(self):
        self.path(self.layer).write_bytes(b"GGUFabc")
        self.assertFalse(self.verify())
        self.manifest["layers"][0] = self.put(b"BAD!" + bytes(weights.LIMIT), weights.MODEL)
        self.build()
        self.assertFalse(self.verify())
        self.manifest["layers"][0] = self.put(b"GGUF" + bytes(weights.LIMIT), weights.MODEL)
        self.build()
        self.assertTrue(self.verify())
        self.manifest["layers"][0]["size"] += 1
        self.build()
        self.assertFalse(self.verify())
        self.manifest["layers"][0]["size"] -= 1
        self.build()
        self.path(self.extra).unlink()
        self.assertFalse(self.verify())
