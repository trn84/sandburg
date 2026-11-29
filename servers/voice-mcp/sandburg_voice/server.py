"""MCP server for speech synthesis (text-to-speech) and speech recognition (speech-to-text).

Tools:
  speak          Convert text to speech (Qwen3-TTS): preset voices, a voice from a
                 description, or a cloned voice
  list_voices    List the preset and saved voices and the languages
  transcribe     Convert audio/video to text and optionally subtitles (SRT) (Whisper)
  unload_models  Remove the models from GPU memory immediately

The models are only loaded on the first call and unloaded again after 10 minutes
without a call, so ComfyUI and Blender can use the GPU memory.
Relative paths are resolved against SANDBURG_PROJECTS (default: /workspace/projects).
"""

from __future__ import annotations

import contextlib
import functools
import gc
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Literal

from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError

PROJECTS = Path(os.environ.get("SANDBURG_PROJECTS", "/workspace/projects"))
AUDIO_DIR = PROJECTS / "audio"
VOICES_DIR = AUDIO_DIR / "voices"  # saved voices: <name>.wav + <name>.txt (its transcript)
PRESETS_DIR = VOICES_DIR / ".presets"  # reference clips of the preset voices, per language
IDLE_SECONDS = 10 * 60
WHISPER_MODEL = "openai/whisper-large-v3-turbo"
TTS_MODELS = {
    "design": "Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign",  # voice from a description
    "clone": "Qwen/Qwen3-TTS-12Hz-1.7B-Base",  # voice cloning
}
LANGUAGES = {
    "en": "English", "de": "German", "fr": "French", "es": "Spanish", "it": "Italian",
    "pt": "Portuguese", "ru": "Russian", "zh": "Chinese", "ja": "Japanese", "ko": "Korean",
}
# Preset voices are descriptions. On first use in a language, the VoiceDesign model
# speaks REFERENCE_SENTENCES in that voice; that clip is kept in PRESETS_DIR and
# every text is cloned from it, so a preset sounds the same in every call.
PRESETS = {
    "warm_female": "Warm, clear female voice in her thirties, calm and friendly, natural pace.",
    "bright_female": "Bright, lively young female voice, cheerful and energetic, clear articulation.",
    "clear_male": "Clear, friendly male voice in his thirties, relaxed, natural pace.",
    "narrator": "Deep, calm male narrator voice, warm and measured, like an audiobook.",
}
DEFAULT_PRESET = "warm_female"
REFERENCE_SENTENCES = {
    "en": "The morning was quiet and clear. We packed our bags, checked the map once more, and set off toward the hills before the sun was high.",
    "de": "Der Morgen war ruhig und klar. Wir packten unsere Taschen, warfen noch einen Blick auf die Karte und brachen zu den Hügeln auf, bevor die Sonne hoch stand.",
    "fr": "La matinée était calme et claire. Nous avons préparé nos sacs, regardé la carte une dernière fois, puis nous sommes partis vers les collines avant que le soleil ne soit haut.",
    "es": "La mañana estaba tranquila y despejada. Preparamos las mochilas, miramos el mapa una vez más y salimos hacia las colinas antes de que el sol estuviera alto.",
    "it": "La mattina era tranquilla e limpida. Abbiamo preparato gli zaini, controllato la mappa ancora una volta e siamo partiti verso le colline prima che il sole fosse alto.",
    "pt": "A manhã estava calma e clara. Arrumamos as mochilas, olhamos o mapa mais uma vez e partimos em direção às colinas antes que o sol estivesse alto.",
    "ru": "Утро было тихим и ясным. Мы собрали рюкзаки, ещё раз посмотрели на карту и отправились к холмам, пока солнце не поднялось высоко.",
    "zh": "早晨安静而晴朗。我们收拾好背包，又看了一眼地图，趁太阳还没升高就朝山丘出发了。",
    "ja": "朝は静かで晴れていた。私たちは荷物をまとめ、もう一度地図を確かめてから、日が高くなる前に丘へ向かって出発した。",
    "ko": "아침은 조용하고 맑았다. 우리는 가방을 챙기고 지도를 한 번 더 확인한 뒤, 해가 높이 뜨기 전에 언덕을 향해 출발했다.",
}
VOICE_NAME = re.compile(r"^[a-z0-9][a-z0-9_-]{0,63}$")
MAX_CHUNK_CHARS = 400  # one generation covers at most about 2.5 minutes of speech
BATCH_SIZE = 4  # chunks generated together
SENTENCE_PAUSE = 0.15  # seconds between chunks of one paragraph
PARAGRAPH_PAUSE = 0.4  # seconds between paragraphs
MAX_INLINE_WORDS = 300  # longer word lists are only written to the file

server = MCPServer(
    name="sandburg-voice",
    instructions=(
        "Speech synthesis and speech recognition on the Sandburg's GPU. Results end up under "
        "/workspace/projects/audio and can be fetched via the file server. The first call "
        "loads the models (the very first time including the download) and therefore takes longer. "
        "Clone a voice only with the consent of the person it belongs to."
    ),
)


class _Models:
    """Holds the models, loads them on demand and unloads them when idle."""

    def __init__(self) -> None:
        self.lock = threading.RLock()
        self.tts: dict[str, Any] = {}
        self.asr: Any = None
        self.last_used = time.monotonic()
        threading.Thread(target=self._idle_watch, daemon=True).start()

    @staticmethod
    def device() -> str:
        import torch

        return "cuda" if torch.cuda.is_available() else "cpu"

    def touch(self) -> None:
        self.last_used = time.monotonic()

    def get_tts(self, kind: str) -> Any:
        """One of the two Qwen3-TTS models (design, clone)."""
        with self.lock:
            if kind not in self.tts:
                import torch
                from qwen_tts import Qwen3TTSModel

                cuda = self.device() == "cuda"
                self.tts[kind] = Qwen3TTSModel.from_pretrained(
                    TTS_MODELS[kind],
                    device_map="cuda:0" if cuda else "cpu",
                    dtype=torch.bfloat16 if cuda else torch.float32,
                )
            self.touch()
            return self.tts[kind]

    def get_asr(self) -> Any:
        with self.lock:
            if self.asr is None:
                import torch
                from transformers import pipeline

                device = self.device()
                self.asr = pipeline(
                    "automatic-speech-recognition",
                    model=WHISPER_MODEL,
                    dtype=torch.float16 if device == "cuda" else torch.float32,
                    device=device,
                )
            self.touch()
            return self.asr

    def unload(self) -> list[str]:
        with self.lock:
            unloaded = [f"tts-{kind}" for kind in self.tts] + (["asr"] if self.asr is not None else [])
            self.tts = {}
            self.asr = None
            if unloaded:
                gc.collect()
                try:
                    import torch

                    if torch.cuda.is_available():
                        torch.cuda.empty_cache()
                except ImportError:
                    pass
            return unloaded

    def _idle_watch(self) -> None:
        while True:
            time.sleep(30)
            if time.monotonic() - self.last_used > IDLE_SECONDS:
                self.unload()


MODELS = _Models()


# --- Helpers ------------------------------------------------------------------


def _resolve(path: str) -> Path:
    p = Path(path).expanduser()
    return p if p.is_absolute() else PROJECTS / p


def _existing(path: str) -> Path:
    p = _resolve(path)
    if not p.is_file():
        raise ValueError(f"file not found: {p}")
    return p


def _ffmpeg(*args: str) -> None:
    proc = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args],
                          capture_output=True, text=True, timeout=600)
    if proc.returncode != 0:
        raise RuntimeError(f"ffmpeg failed: {proc.stderr.strip()[-2000:]}")


def _language(language: str | None) -> tuple[str | None, str]:
    """Return (language code or None for automatic, Qwen3-TTS language name)."""
    if not language:
        return None, "Auto"
    code = language.lower().strip().split("-")[0]  # "en-GB" -> "en"
    if code not in LANGUAGES:
        raise ValueError(f"language '{language}' is not supported. Supported: {', '.join(LANGUAGES)}")
    return code, LANGUAGES[code]


def _chunks(text: str) -> list[tuple[str, float]]:
    """Split text into pieces short enough for one generation, each with the pause after it.

    Paragraphs (separated by a blank line) are split at sentence ends only when they
    are too long; sentences are then packed into chunks of up to MAX_CHUNK_CHARS.
    """
    chunks: list[tuple[str, float]] = []
    paragraphs = [re.sub(r"\s+", " ", p).strip() for p in re.split(r"\n\s*\n", text)]
    for paragraph in (p for p in paragraphs if p):
        sentences = re.split(r"(?<=[.!?…。！？])\s+", paragraph)
        current = ""
        for sentence in sentences:
            if current and len(current) + 1 + len(sentence) > MAX_CHUNK_CHARS:
                chunks.append((current, SENTENCE_PAUSE))
                current = sentence
            else:
                current = f"{current} {sentence}".strip()
        if current:
            chunks.append((current, PARAGRAPH_PAUSE))
    return chunks


def _output_path(filename: str | None, ext: str) -> Path:
    if filename:
        p = _resolve(filename)
        if p.suffix.lower() != f".{ext}":
            p = p.with_suffix(f".{ext}")
        if not Path(filename).is_absolute() and len(Path(filename).parts) == 1:
            p = AUDIO_DIR / p.name  # just a file name: put it in the audio folder
    else:
        p = AUDIO_DIR / f"speech-{time.strftime('%Y%m%d-%H%M%S')}.{ext}"
    p.parent.mkdir(parents=True, exist_ok=True)
    return p


def _saved_voices() -> list[str]:
    if not VOICES_DIR.is_dir():
        return []
    return sorted(p.stem for p in VOICES_DIR.glob("*.wav") if p.with_suffix(".txt").is_file())


def _check_new_voice_name(name: str) -> None:
    if not VOICE_NAME.match(name):
        raise ValueError("save_voice: lowercase letters, digits, _ and - only (at most 64 characters)")
    if name in PRESETS:
        raise ValueError(f"save_voice: '{name}' is a preset voice; choose another name")


def _preset_reference(name: str, code: str) -> tuple[str, str]:
    """(clip, transcript) of a preset voice in one language; designed on first use."""
    wav, txt = PRESETS_DIR / f"{name}-{code}.wav", PRESETS_DIR / f"{name}-{code}.txt"
    if not (wav.is_file() and txt.is_file()):
        import soundfile

        sentence = REFERENCE_SENTENCES[code]
        out, rate = MODELS.get_tts("design").generate_voice_design(
            text=sentence, instruct=PRESETS[name], language=LANGUAGES[code])
        PRESETS_DIR.mkdir(parents=True, exist_ok=True)
        soundfile.write(str(wav), out[0], rate)
        txt.write_text(sentence + "\n", encoding="utf-8")
    return str(wav), txt.read_text(encoding="utf-8").strip()


def _as_wav(src: Path, tmp: str, rate: int = 24000) -> str:
    """Mono WAV copy of any audio/video file, which every model reads."""
    wav = Path(tmp) / f"{src.stem}-{rate}.wav"
    _ffmpeg("-i", str(src), "-vn", "-ac", "1", "-ar", str(rate), str(wav))
    return str(wav)


def _asr(wav: str, language: str | None, words: bool) -> dict:
    """Run Whisper on a 16 kHz mono WAV; words=True times single words."""
    asr = MODELS.get_asr()
    generate_kwargs: dict[str, Any] = {"task": "transcribe"}
    if language:
        generate_kwargs["language"] = language
    with MODELS.lock:
        result = asr(wav, return_timestamps="word" if words else True, chunk_length_s=30,
                     batch_size=8, generate_kwargs=generate_kwargs)
        MODELS.touch()
    return result


def _srt_time(seconds: float) -> str:
    ms = int(round(max(seconds, 0) * 1000))
    h, ms = divmod(ms, 3_600_000)
    m, ms = divmod(ms, 60_000)
    s, ms = divmod(ms, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def to_srt(chunks: list[dict]) -> str:
    lines = []
    for i, chunk in enumerate(chunks, 1):
        start, end = chunk.get("timestamp") or (None, None)
        start = start or 0.0
        end = end if end is not None else start + 2.0
        lines += [str(i), f"{_srt_time(start)} --> {_srt_time(end)}", chunk.get("text", "").strip(), ""]
    return "\n".join(lines)


# --- Tools --------------------------------------------------------------------


def tool(fn: Any) -> Any:
    """Register fn as a tool whose errors reach the client with their message.

    The MCP SDK reports anything but ToolError only as "Error executing tool <name>",
    which hides both our own ValueErrors and the cause of crashes. qwen_tts prints
    warnings to stdout, which carries the MCP messages, so stdout goes to stderr
    while a tool runs (the transport keeps its own handle on the real stdout).
    """

    @functools.wraps(fn)
    def wrapper(*args: Any, **kwargs: Any) -> Any:
        try:
            with contextlib.redirect_stdout(sys.stderr):
                return fn(*args, **kwargs)
        except ToolError:
            raise
        except Exception as exc:
            raise ToolError(f"{type(exc).__name__}: {exc}") from exc

    return server.tool()(wrapper)


@tool
def speak(
    text: str,
    language: str | None = None,
    voice: str | None = None,
    voice_description: str | None = None,
    reference_audio: str | None = None,
    reference_text: str | None = None,
    save_voice: str | None = None,
    filename: str | None = None,
    format: Literal["wav", "mp3"] = "wav",
    speed: float = 1.0,
    timestamps: bool = False,
) -> dict:
    """Convert text to spoken language and save it as an audio file.

    Texts of any length are fine (whole chapters); paragraphs separated by a blank
    line get a short pause. Choose the voice in one of three ways:
    - voice: a preset voice (see list_voices) or a voice saved earlier with save_voice.
      Default: warm_female.
    - voice_description: describe the voice in words, e.g. "deep, calm male voice,
      slightly husky, speaks slowly". Best written in English or Chinese.
    - reference_audio: clone the voice in an audio or video file (a few seconds of clear
      speech of a single speaker, ideally 5–15 s). Only with the consent of that person.
    With save_voice, the described or cloned voice is stored under that name and can be
    used again later as voice, so a character keeps the same voice across calls.

    Args:
        text: The text to speak.
        language: Language code: en, de, fr, es, it, pt, ru, zh, ja, ko. If omitted, the
                  model detects it; giving it improves the pronunciation.
        voice: Name of a preset or saved voice.
        voice_description: Voice described in words (instead of voice).
        reference_audio: File with the voice to clone (instead of voice).
        reference_text: What is said in reference_audio; transcribed with Whisper if omitted.
        save_voice: Store the described or cloned voice under this name.
        filename: Destination file; a bare name ends up in /workspace/projects/audio/.
        format: "wav" or "mp3".
        speed: Playback rate applied afterwards, 0.5 (slow) to 2.0 (fast). For a natural
               change in pace, describe it in voice_description instead.
        timestamps: Also return when each word is spoken (start/end in seconds) and write
                    them to <file>.words.json, e.g. for subtitles in sync with the speech.
                    The words come from Whisper listening to the result, in any language.
    """
    if sum(x is not None for x in (voice, voice_description, reference_audio)) > 1:
        raise ValueError("give only one of voice, voice_description and reference_audio")
    if save_voice:
        if not (voice_description or reference_audio):
            raise ValueError("save_voice needs voice_description or reference_audio")
        _check_new_voice_name(save_voice)
    if not 0.5 <= speed <= 2.0:
        raise ValueError("speed must be between 0.5 and 2.0")
    code, lang_name = _language(language)
    chunks = _chunks(text)
    if not chunks:
        raise ValueError("no text given")
    out = _output_path(filename, format)

    import numpy as np
    import soundfile

    texts = [c for c, _ in chunks]
    wavs: list[Any] = []
    rate = 24000
    used_voice: str
    with tempfile.TemporaryDirectory() as tmp, MODELS.lock:
        ref: tuple[Any, str] | None = None  # (audio, transcript) to clone from
        if voice_description:
            # Described voices vary from one generation to the next. The first chunk is
            # generated from the description, every further one cloned from it.
            design = MODELS.get_tts("design")
            first, rate = design.generate_voice_design(text=texts[0], instruct=voice_description,
                                                       language=lang_name)
            wavs.append(first[0])
            ref = ((first[0], rate), texts[0])
            used_voice = "description"
        elif reference_audio:
            src = _existing(reference_audio)
            ref_wav = _as_wav(src, tmp)
            if not reference_text:
                reference_text = (_asr(_as_wav(src, tmp, 16000), code, words=False).get("text") or "").strip()
                if not reference_text:
                    raise ValueError("no speech found in reference_audio")
            ref = (ref_wav, reference_text)
            used_voice = "clone"
        elif voice and voice.lower() not in PRESETS:
            name = voice.lower()
            if name not in _saved_voices():
                raise ValueError(f"unknown voice '{voice}'. list_voices returns the available voices.")
            ref = (str(VOICES_DIR / f"{name}.wav"), (VOICES_DIR / f"{name}.txt").read_text(encoding="utf-8").strip())
            used_voice = name
        else:
            used_voice = voice.lower() if voice else DEFAULT_PRESET
            # Without a language, the reference is English; the text is still read as given.
            ref = _preset_reference(used_voice, code or "en")

        if ref is not None:
            clone = MODELS.get_tts("clone")
            prompt = clone.create_voice_clone_prompt(ref_audio=ref[0], ref_text=ref[1])
            rest = texts[len(wavs):]
            for i in range(0, len(rest), BATCH_SIZE):
                batch = rest[i:i + BATCH_SIZE]
                out_wavs, rate = clone.generate_voice_clone(text=batch, language=[lang_name] * len(batch),
                                                            voice_clone_prompt=prompt)
                wavs += out_wavs
                MODELS.touch()
            if save_voice:
                VOICES_DIR.mkdir(parents=True, exist_ok=True)
                audio_ref = ref[0]
                if isinstance(audio_ref, tuple):
                    soundfile.write(str(VOICES_DIR / f"{save_voice}.wav"), audio_ref[0], audio_ref[1])
                else:
                    shutil.copyfile(audio_ref, VOICES_DIR / f"{save_voice}.wav")
                (VOICES_DIR / f"{save_voice}.txt").write_text(ref[1] + "\n", encoding="utf-8")

        pieces = []
        for wav, (_, pause) in zip(wavs, chunks):
            pieces += [np.asarray(wav, dtype=np.float32), np.zeros(int(rate * pause), dtype=np.float32)]
        audio = np.concatenate(pieces[:-1])  # no pause after the last chunk
        raw = Path(tmp) / "speech.wav"
        soundfile.write(str(raw), audio, rate)
        duration = len(audio) / rate

        if speed != 1.0:
            sped = Path(tmp) / "speed.wav"
            _ffmpeg("-i", str(raw), "-filter:a", f"atempo={speed}", str(sped))
            raw, duration = sped, duration / speed
        if format == "mp3":
            _ffmpeg("-i", str(raw), "-codec:a", "libmp3lame", "-q:a", "2", str(out))
        else:
            shutil.copyfile(raw, out)

    answer: dict[str, Any] = {
        "output": str(out),
        "duration_s": round(duration, 2),
        "language": code or "auto",
        "voice": used_voice,
    }
    if save_voice:
        answer["saved_voice"] = save_voice
    if timestamps:
        with tempfile.TemporaryDirectory() as tmp:
            result = _asr(_as_wav(out, tmp, 16000), code, words=True)
        words = []
        for chunk in result.get("chunks") or []:
            start, end = chunk.get("timestamp") or (None, None)
            word = (chunk.get("text") or "").strip()
            if word and start is not None:
                words.append({"word": word, "start": round(start, 3),
                              "end": round(end if end is not None else start, 3)})
        words_path = out.with_suffix(".words.json")
        words_path.write_text(json.dumps(words, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        answer["words_file"] = str(words_path)
        if len(words) <= MAX_INLINE_WORDS:
            answer["words"] = words
        else:
            answer["note"] = f"{len(words)} words; the timings are only in words_file"
    return answer


@tool
def list_voices() -> dict:
    """List the preset voices, the voices saved with speak(save_voice=...) and the languages.

    Every voice speaks every language.
    """
    return {
        "preset": PRESETS,
        "saved": _saved_voices(),
        "default": DEFAULT_PRESET,
        "languages": LANGUAGES,
    }


@tool
def transcribe(
    audio: str,
    language: str | None = None,
    subtitles: bool = False,
    output_dir: str | None = None,
) -> dict:
    """Convert an audio or video file to text, optionally with subtitles (SRT).

    Args:
        audio: Path to the file (WAV, MP3, M4A, MP4, MKV …).
        language: Language code such as "en"; if omitted, Whisper detects the language itself.
        subtitles: Also write an .srt file with timestamps.
        output_dir: Folder for .txt/.srt; default is /workspace/projects/audio/transcripts.
    """
    src = _existing(audio)
    out_dir = _resolve(output_dir) if output_dir else AUDIO_DIR / "transcripts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        result = _asr(_as_wav(src, tmp, 16000), language, words=False)

    text = (result.get("text") or "").strip()
    txt_path = out_dir / f"{src.stem}.txt"
    txt_path.write_text(text + "\n", encoding="utf-8")
    answer: dict[str, Any] = {"text": text[:20000], "text_file": str(txt_path)}
    if len(text) > 20000:
        answer["note"] = "text truncated; full text in text_file"
    if subtitles:
        srt_path = out_dir / f"{src.stem}.srt"
        srt_path.write_text(to_srt(result.get("chunks") or []), encoding="utf-8")
        answer["subtitle_file"] = str(srt_path)
    return answer


@tool
def unload_models() -> dict:
    """Remove the speech models from (GPU) memory immediately."""
    return {"unloaded": MODELS.unload()}


def main() -> None:
    if not shutil.which("ffmpeg"):
        raise SystemExit("ffmpeg is missing")
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    server.run("stdio")


if __name__ == "__main__":
    main()
