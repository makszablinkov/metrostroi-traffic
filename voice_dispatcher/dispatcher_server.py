#!/usr/bin/env python3
"""
Metrostroi AI Traffic - Local Train-Radio Voice Dispatcher Server
Uses local Supertonic 3 ONNX (from OpenBot/runtimes/supertonic-3-int8)
with pure-NumPy Moscow Metro train-radio bandpass filter.
"""
import hashlib
import io
import os
import threading
import unicodedata
import urllib.parse
import wave
from collections import OrderedDict
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np
import onnxruntime as ort

HOST = "127.0.0.1"
PORT = 18765
SAMPLE_RATE = 44100
MAX_CACHE = 80
AUDIO_CACHE: "OrderedDict[str, bytes]" = OrderedDict()
SYNTH_LOCK = threading.Lock()

MODEL_DIR = os.path.join(
    os.path.expanduser("~"),
    "AppData", "Roaming", "OpenBot", "runtimes", "supertonic-3-int8"
)


class Supertonic3Engine:
    def __init__(self, model_dir: str):
        vb = open(os.path.join(model_dir, "voice.bin"), "rb").read()
        self.ttl_all = np.frombuffer(vb, dtype=np.float32, count=10 * 50 * 256, offset=48).reshape(10, 50, 256)
        self.dp_all = np.frombuffer(vb, dtype=np.float32, count=10 * 8 * 16, offset=48 + 10 * 50 * 256 * 4).reshape(10, 8, 16)
        self.indexer = np.fromfile(os.path.join(model_dir, "unicode_indexer.bin"), dtype=np.int32)

        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 4
        opts.inter_op_num_threads = 1
        self.dp_sess = ort.InferenceSession(os.path.join(model_dir, "duration_predictor.int8.onnx"), opts, providers=["CPUExecutionProvider"])
        self.te_sess = ort.InferenceSession(os.path.join(model_dir, "text_encoder.int8.onnx"), opts, providers=["CPUExecutionProvider"])
        self.ve_sess = ort.InferenceSession(os.path.join(model_dir, "vector_estimator.int8.onnx"), opts, providers=["CPUExecutionProvider"])
        self.voc_sess = ort.InferenceSession(os.path.join(model_dir, "vocoder.int8.onnx"), opts, providers=["CPUExecutionProvider"])
        print("[Supertonic 3] Local ONNX engine loaded successfully!")

    def synthesize(self, text: str, voice_idx: int = 0, speed: float = 1.05, steps: int = 6) -> np.ndarray:
        norm = unicodedata.normalize("NFKD", text.strip())
        tagged = f"<ru>{norm}</ru>"
        ids = [int(self.indexer[ord(c)]) for c in tagged if ord(c) < len(self.indexer) and self.indexer[ord(c)] >= 0]
        if not ids:
            return np.zeros(int(SAMPLE_RATE * 0.2), dtype=np.float32)

        text_ids = np.array([ids], dtype=np.int64)
        text_mask = np.ones((1, 1, len(ids)), dtype=np.float32)
        v = max(0, min(9, int(voice_idx)))
        style_ttl = self.ttl_all[v : v + 1]
        style_dp = self.dp_all[v : v + 1]

        dur = self.dp_sess.run(None, {"text_ids": text_ids, "style_dp": style_dp, "text_mask": text_mask})[0]
        dur_sec = float(np.sum(dur)) / max(0.7, min(1.5, speed))
        latent_len = max(1, int(np.ceil(dur_sec * SAMPLE_RATE / (512 * 6))))

        text_emb = self.te_sess.run(None, {"text_ids": text_ids, "style_ttl": style_ttl, "text_mask": text_mask})[0]
        latent_mask = np.ones((1, 1, latent_len), dtype=np.float32)

        seed = int(hashlib.md5(text.encode("utf-8")).hexdigest()[:8], 16)
        rng = np.random.default_rng(seed)
        xt = rng.standard_normal((1, 144, latent_len)).astype(np.float32) * latent_mask

        total_step = np.array([float(steps)], dtype=np.float32)
        for s in range(steps):
            cur_step = np.array([float(s)], dtype=np.float32)
            xt = self.ve_sess.run(None, {
                "noisy_latent": xt,
                "text_emb": text_emb,
                "style_ttl": style_ttl,
                "latent_mask": latent_mask,
                "text_mask": text_mask,
                "current_step": cur_step,
                "total_step": total_step,
            })[0]

        wav = self.voc_sess.run(None, {"latent": xt})[0][0]
        # Trim trailing silence gently based on predicted duration
        target_samples = min(len(wav), int((dur_sec + 0.25) * SAMPLE_RATE))
        return wav[:target_samples].astype(np.float32)


def apply_train_radio_fx(wav: np.ndarray, alert: bool = False) -> bytes:
    """Apply subtle Moscow Metro train-radio bandpass (320-3400 Hz) + gentle compression + faint static."""
    n = len(wav)
    if n == 0:
        return b""

    # FFT bandpass filter 320 Hz .. 3400 Hz
    spec = np.fft.rfft(wav)
    freqs = np.fft.rfftfreq(n, d=1.0 / SAMPLE_RATE)
    hp = np.clip((freqs - 240.0) / 140.0, 0.0, 1.0)
    lp = np.clip((3800.0 - freqs) / 600.0, 0.0, 1.0)
    # Slight midrange presence boost around 1400 Hz like a real train handset
    mid_boost = 1.0 + 0.35 * np.exp(-0.5 * ((freqs - 1450.0) / 550.0) ** 2)
    filtered = np.fft.irfft(spec * hp * lp * mid_boost, n=n).astype(np.float32)

    # Normalize + soft radio saturation
    peak = float(np.max(np.abs(filtered))) + 1e-6
    filtered = filtered / peak
    filtered = np.tanh(filtered * (1.55 if alert else 1.35)) * 0.85

    # Ultra-subtle radio carrier static
    rng = np.random.default_rng(1337)
    static = rng.standard_normal(n).astype(np.float32) * 0.008
    out = np.clip(filtered + static, -0.98, 0.98)

    pcm16 = (out * 32767.0).astype(np.int16)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm16.tobytes())
    return buf.getvalue()


ENGINE = Supertonic3Engine(MODEL_DIR)


def get_audio(text: str, voice_key: str, alert: bool) -> bytes:
    key = hashlib.sha1(f"{voice_key}|{alert}|{text}".encode("utf-8")).hexdigest()
    if key in AUDIO_CACHE:
        AUDIO_CACHE.move_to_end(key)
        return AUDIO_CACHE[key]

    # Supertonic 3 voices: 0..4 (M1..M5), 5..9 (F1..F5)
    voice_idx = 0 if voice_key == "male" else 5
    speed = 1.08 if alert else 1.04

    with SYNTH_LOCK:
        wav = ENGINE.synthesize(text, voice_idx=voice_idx, speed=speed, steps=6)
    data = apply_train_radio_fx(wav, alert=alert)

    if data:
        AUDIO_CACHE[key] = data
        if len(AUDIO_CACHE) > MAX_CACHE:
            AUDIO_CACHE.popitem(last=False)
    return data


class DispatcherHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"[Dispatcher Supertonic-3] {self.address_string()} - {fmt % args}")

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/health":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            try:
                self.wfile.write(b"OK Supertonic-3")
            except (ConnectionResetError, BrokenPipeError):
                pass
            return

        if parsed.path in ("/speak", "/speak.wav", "/speak.mp3"):
            qs = urllib.parse.parse_qs(parsed.query)
            text = (qs.get("text", [""])[0] or "").strip()
            voice = (qs.get("voice", ["male"])[0] or "male").lower()
            alert = (qs.get("alert", ["0"])[0] == "1")
            if not text:
                self.send_response(400)
                self.end_headers()
                return

            text = text[:280]
            data = get_audio(text, voice, alert)
            if not data:
                self.send_response(500)
                self.end_headers()
                return

            try:
                self.send_response(200)
                self.send_header("Content-Type", "audio/wav")
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(data)
            except (ConnectionResetError, BrokenPipeError):
                pass
            return

        self.send_response(404)
        self.end_headers()


def main():
    server = ThreadingHTTPServer((HOST, PORT), DispatcherHandler)
    print(f"Metrostroi Supertonic-3 Dispatcher Server listening on http://{HOST}:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
