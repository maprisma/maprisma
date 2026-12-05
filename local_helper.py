"""The local helper: a model server on this computer (llama.cpp, Ollama, LM Studio, or vLLM, Jan,
KoboldCpp and Strata when they serve on one of LOCAL_PORTS) that answers the AI help needing no web with
one of its models. Since 2.2.8 (as AI Agents Map 2.4.0) the app asks the server itself: no agent program
(Pi or any other) is started for it, and the agent helpers before ({agent, provider, model} settings,
"local-helper…" consent ids) are void. Which server and model is the user's choice (Settings › AI help);
the app suggests the largest chat model the graphics card holds.

The request itself (one POST /v1/chat/completions to 127.0.0.1:<port>, sent only when the socket that
accepted this very connection is this account's own) exists in the Dart core only
(local_server.dart): this module is the reference for the parity tests and runs nowhere in the app.
Nothing promises that a question stays on this PC: the server, or a proxy behind its port, may pass it on.
"""

from __future__ import annotations

import hashlib
import json
import re
from dataclasses import dataclass

# Model names that are not chat models: speech, embeddings, rerankers, tokenizers, vision parts.
NOT_CHAT = re.compile(r"tts|whisper|embed|rerank|tokenizer|mmproj|clip|vae|diffusion|flux|sdxl|"
                      r"stable-?diffusion|speech|asr|vision-encoder", re.IGNORECASE)
REMOTE_TAG = re.compile(r"[:-]cloud$", re.IGNORECASE)   # Ollama's cloud models: left out (best effort only)
MODEL_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:/@+-]{0,127}$")
LOCAL_PORTS = (8080, 11434, 1234)    # llama-server, Ollama, LM Studio (plugin_ai LOCAL_PORTS)
USUAL_PORTS = {"llamacpp": 8080, "lmstudio": 1234, "ollama": 11434, "vllm": 8000, "jan": 6767,
               "koboldcpp": 5001, "strata": 8080}
GPU_SHARE = 0.85            # of the card's memory a helper model may take (its context needs the rest)
MIN_BYTES = 2 * 1024 ** 3   # smaller models answer AI help questions too poorly
CONSENT_PREFIX = "local-server-v3:"


@dataclass(frozen=True)
class Candidate:
    runtime: str            # the model server's key ("llamacpp", "ollama", "lmstudio", …)
    name: str               # its name as the map shows it ("llama.cpp")
    port: int               # its port on 127.0.0.1: the only thing the send is built from
    model: str              # the model as the server names it
    size: int = 0           # its file, bytes (0: not known)

    @property
    def key(self) -> dict:
        """What Settings keeps (ai_local_helper) and the consent is keyed on."""
        return {"runtime": self.runtime, "port": self.port, "model": self.model}


def server_port(rt) -> int | None:
    """The port a detected model server serves on: from its address, else its usual one."""
    match = re.search(r":([0-9]{1,5})(?:/.*)?$", getattr(rt, "address", "") or "")
    port = int(match.group(1)) if match else 0
    return port if 0 < port < 65536 else USUAL_PORTS.get(getattr(rt, "key", ""))


def candidates(runtimes, size_of=None) -> list[Candidate]:
    """Every (installed model server on a port of LOCAL_PORTS, chat model of it)."""
    import llm_engine
    found = []
    for rt in runtimes:
        if not getattr(rt, "installed", False):
            continue
        port = server_port(rt)
        if port not in LOCAL_PORTS:
            continue
        for model in rt.models or ():
            name = str(model)
            if NOT_CHAT.search(name) or REMOTE_TAG.search(name) or not MODEL_NAME.match(name):
                continue
            try:
                size = size_of(rt, name) if size_of else llm_engine.of(rt).model_size(rt, name)
            except (OSError, ValueError):
                size = 0
            found.append(Candidate(rt.key, rt.name or rt.key, port, name, size or 0))
    return found


def suggest(found: list[Candidate], vram: int) -> Candidate | None:
    """The largest chat model that fits the card (with room for its context); without sizes or a card
    the first one."""
    if not found:
        return None
    limit = vram * GPU_SHARE if vram else 0
    sized = [c for c in found if c.size >= MIN_BYTES and (not limit or c.size <= limit)]
    if sized:
        return max(sized, key=lambda c: c.size)
    return found[0] if not any(c.size for c in found) else None


def chosen(found: list[Candidate], setting) -> Candidate | None:
    """The helper confirmed in Settings, while it is still there (its server, port and model). Any other
    shape, such as the agent helpers' {agent, provider, model} before 2.2.8, reads as Off."""
    if not isinstance(setting, dict) or set(setting) != {"runtime", "port", "model"}:
        return None
    return next((c for c in found if c.key == setting), None)


def consent_id(candidate: Candidate) -> str:
    """The local helper as the user approves it for private data: a digest of its server kind, port
    and model (local_helper.dart helperConsentId)."""
    exact = json.dumps([candidate.runtime, candidate.port, candidate.model], separators=(",", ":"),
                       ensure_ascii=False)
    return CONSENT_PREFIX + hashlib.sha256(exact.encode("utf-8")).hexdigest()


def label(candidate: Candidate, runtime_name: str = "") -> str:
    """The server, the address the question goes to, and the model: "llama.cpp at 127.0.0.1:8080 · gemma"."""
    return f"{runtime_name or candidate.name} at 127.0.0.1:{candidate.port} · {candidate.model}"
