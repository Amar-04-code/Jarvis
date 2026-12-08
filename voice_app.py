"""Local conversation, with no external requests during normal operation."""

import argparse
from collections import deque
from datetime import date
import json
import math
import os
from pathlib import Path
import queue
import re
import threading
import time
import tkinter as tk
from tkinter import messagebox
from urllib.error import HTTPError, URLError
from urllib.request import ProxyHandler, Request, build_opener

CHAT_MODEL = "qwen2.5:1.5b"
ROOT = Path(__file__).resolve().parent
SPEECH_DIR = ROOT / ".runtime" / "speech"
STARTUP = Path(os.environ["APPDATA"]) / "Microsoft/Windows/Start Menu/Programs/Startup/Personal JARVIS.lnk"
PLAN = Path(os.environ["LOCALAPPDATA"]) / "PersonalJarvis" / "plan.txt"
SYSTEM = (
    "You are JARVIS, a personal voice assistant. Reply in plain spoken language. "
    "Keep routine answers brief. Use the conversation for follow-up questions. "
    "Never claim to perform actions that you did not perform."
)


def local_reply(history, utterance):
    messages = [
        {"role": "system", "content": SYSTEM},
        *history,
        {"role": "user", "content": utterance},
    ]
    req = Request(
        "http://127.0.0.1:11434/api/chat",
        data=json.dumps({
            "model": CHAT_MODEL, "messages": messages,
            "stream": False, "options": {"num_predict": 160},
        }).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    try:
        with build_opener(ProxyHandler({})).open(req, timeout=90) as response:
            reply = json.load(response)["message"]["content"].strip()
    except HTTPError as exc:
        raise RuntimeError("Ollama could not answer. Run Setup Voice to check the model.") from exc
    except (URLError, TimeoutError) as exc:
        raise RuntimeError("Open Ollama and try again. It must be running on this PC.") from exc
    if not reply:
        raise RuntimeError("The local model returned an empty reply.")
    return reply


def daily_plan(utterance):
    """Perform the locally supported plan actions without passing data to the model."""
    command = utterance.strip().rstrip(".!?")
    prefix = date.today().isoformat() + " "
    task = re.fullmatch(r"(?:please )?(?:add|put|write down) (.+?) (?:to|on) my (?:plan|list)", command, re.I)
    if task:
        PLAN.parent.mkdir(parents=True, exist_ok=True)
        with PLAN.open("a", encoding="utf-8-sig") as plan:
            plan.write(prefix + " ".join(task[1].split()) + "\n")
        return "Added to your plan for today."
    if re.fullmatch(r"(?:(?:please )?(?:read|show|tell me) (?:my plan|my plans|my tasks)(?: for today)?|what(?: is|'s) on my plan(?: for today)?)", command, re.I):
        lines = PLAN.read_text(encoding="utf-8-sig").splitlines() if PLAN.exists() else []
        tasks = [line[len(prefix):].strip() for line in lines if line.startswith(prefix)]
        return "Today, you have " + "; ".join(tasks) + "." if tasks else "Your plan is empty today."
    return None


def record_turn(stop):
    """Capture one utterance, allowing a short pause at the end."""
    import numpy as np
    import sounddevice as sd

    rate = 16000
    frame_samples = 480
    preroll = deque(maxlen=9)
    frames = []
    voiced, quiet = 0, 0
    floor = 0.002
    with sd.InputStream(samplerate=rate, channels=1, dtype="float32", blocksize=frame_samples) as mic:
        while not stop.is_set():
            raw, overflow = mic.read(frame_samples)
            if overflow:
                continue
            frame = raw[:, 0].copy()
            rms = float(np.sqrt(np.mean(np.square(frame))))
            speech = rms >= max(0.009, floor * 3)
            if not frames:
                preroll.append(frame)
                voiced = voiced + 1 if speech else 0
                if not speech:
                    floor = 0.97 * floor + 0.03 * rms
                if voiced >= 4:
                    frames.extend(preroll)
                continue
            frames.append(frame)
            quiet = 0 if speech else quiet + 1
            if quiet >= 27 or len(frames) >= 1000:
                return np.concatenate(frames)
    return None


def speech_model(local_only):
    from faster_whisper import WhisperModel

    return WhisperModel(
        "base", device="cpu", compute_type="int8",
        download_root=str(SPEECH_DIR), local_files_only=local_only,
    )


def set_startup(enabled):
    if enabled:
        from win32com.client import Dispatch

        shortcut = Dispatch("WScript.Shell").CreateShortcut(str(STARTUP))
        shortcut.TargetPath = str(ROOT / ".venv" / "Scripts" / "pythonw.exe")
        shortcut.Arguments = '"' + str(Path(__file__).resolve()) + '"'
        shortcut.WorkingDirectory = str(ROOT)
        shortcut.Save()
    else:
        STARTUP.unlink(missing_ok=True)


def startup_enabled():
    if not STARTUP.exists():
        return False
    from win32com.client import Dispatch

    shortcut = Dispatch("WScript.Shell").CreateShortcut(str(STARTUP))
    return Path(shortcut.TargetPath) == ROOT / ".venv" / "Scripts" / "pythonw.exe"


class VoiceSession(threading.Thread):
    def __init__(self, events):
        super().__init__(daemon=True)
        self.events = events
        self.stop_requested = threading.Event()

    def run(self):
        try:
            self.converse()
        except Exception as exc:
            if not self.stop_requested.is_set():
                self.events.put(("error", str(exc)))
        finally:
            self.events.put(("finished", None))

    def converse(self):
        import pythoncom
        from win32com.client import Dispatch

        pythoncom.CoInitialize()
        try:
            history = deque(maxlen=12)
            model = speech_model(local_only=True)
            speaker = Dispatch("SAPI.SpVoice")
            while not self.stop_requested.is_set():
                self.events.put(("state", "Listening"))
                audio = record_turn(self.stop_requested)
                if audio is None or self.stop_requested.is_set():
                    return
                self.events.put(("state", "Transcribing"))
                segments, _ = model.transcribe(
                    audio, beam_size=1, vad_filter=True, condition_on_previous_text=False,
                )
                utterance = " ".join(segment.text.strip() for segment in segments).strip()
                if not utterance or self.stop_requested.is_set():
                    continue
                if utterance.lower().strip(".!?") in {"stop conversation", "end conversation"}:
                    return
                self.events.put(("state", "Thinking"))
                reply = daily_plan(utterance) or local_reply(list(history), utterance)
                if self.stop_requested.is_set():
                    return
                history.extend((
                    {"role": "user", "content": utterance},
                    {"role": "assistant", "content": reply},
                ))
                self.events.put(("state", "Speaking"))
                speaker.Speak(reply, 17)  # Asynchronous playback, plain text.
                while not speaker.WaitUntilDone(50):
                    if self.stop_requested.is_set():
                        speaker.Speak("", 3)  # Purge queued speech.
                        return
        finally:
            pythoncom.CoUninitialize()


class VoiceWindow:
    BACKGROUND = "#090f18"
    ORB = "#113a3f"
    RINGS = ("#224b51", "#1a373f", "#12252e")

    def __init__(self, root):
        self.root = root
        self.events = queue.Queue()
        self.session = None
        self.greeting = None
        self.state = "Start conversation"
        self.speech_started = None

        root.title("JARVIS Voice")
        root.geometry("520x520")
        root.minsize(280, 280)
        root.configure(bg=self.BACKGROUND)
        self.canvas = tk.Canvas(root, bg=self.BACKGROUND, highlightthickness=0, takefocus=True)
        self.canvas.pack(fill="both", expand=True)
        self.rings = [
            self.canvas.create_oval(0, 0, 0, 0, outline=color, width=2, state="hidden")
            for color in reversed(self.RINGS)
        ]
        self.orb = self.canvas.create_oval(0, 0, 0, 0, fill=self.ORB, outline="#69e5d2", width=2)
        self.label = self.canvas.create_text(
            0, 0, text=self.state, fill="#effffb", font=("Segoe UI", 12, "bold"),
        )
        for item in (self.orb, self.label):
            self.canvas.tag_bind(item, "<Button-1>", self.toggle)
            self.canvas.tag_bind(item, "<Enter>", lambda _: self.canvas.configure(cursor="hand2"))
            self.canvas.tag_bind(item, "<Leave>", lambda _: self.canvas.configure(cursor=""))
        self.canvas.bind("<Configure>", self.draw)
        self.canvas.focus_set()
        root.bind("<Return>", self.toggle)
        root.bind("<space>", self.toggle)
        root.bind("<Escape>", self.stop)
        self.canvas.bind("<Button-3>", self.show_options)
        root.bind("<Shift-F10>", self.show_options)

        self.launch_on_sign_in = tk.BooleanVar(value=startup_enabled())
        self.options = tk.Menu(root, tearoff=False)
        self.options.add_checkbutton(
            label="Start at sign-in", variable=self.launch_on_sign_in, command=self.update_startup,
        )
        root.protocol("WM_DELETE_WINDOW", self.close)
        root.after(33, self.poll)
        root.after(250, self.greet)

    def draw(self, _event=None):
        width, height = self.canvas.winfo_width(), self.canvas.winfo_height()
        x, y = width / 2, height / 2
        radius = min(width, height) * 0.24
        speaking = self.speech_started is not None
        elapsed = time.monotonic() - self.speech_started if speaking else 0
        pulse = (1 - math.cos(elapsed * 2 * math.pi / 1.25)) / 2

        def position(item, size):
            self.canvas.coords(item, x - size, y - size, x + size, y + size)

        position(self.orb, radius * (1 + 0.075 * pulse))
        for index, ring in enumerate(reversed(self.rings)):
            self.canvas.itemconfigure(ring, state="normal" if speaking else "hidden")
            if speaking:
                position(ring, radius * (1.17 + index * 0.15 + pulse * (0.16 + index * 0.06)))
        self.canvas.coords(self.label, x, y)
        self.canvas.itemconfigure(self.label, width=max(1, round(radius * 1.65)))

    def set_state(self, state):
        if state == self.state:
            return
        self.state = state
        self.speech_started = time.monotonic() if state == "Speaking" else None
        self.canvas.itemconfigure(self.label, text=state)
        self.draw()

    def greet(self):
        if self.session:
            return
        try:
            from win32com.client import Dispatch

            self.greeting = Dispatch("SAPI.SpVoice")
            self.greeting.Speak("Hello. What are we doing today?", 17)
            self.set_state("Speaking")
        except Exception:
            self.greeting = None
            self.set_state("Audio unavailable")

    def cancel_greeting(self):
        if self.greeting is not None:
            try:
                self.greeting.Speak("", 3)
            finally:
                self.greeting = None

    def toggle(self, _event=None):
        if self.session:
            self.stop()
            return "break"
        try:
            self.cancel_greeting()
        except Exception:
            pass
        self.set_state("Preparing...")
        self.session = VoiceSession(self.events)
        self.session.start()
        return "break"

    def stop(self, _event=None):
        if self.session:
            self.session.stop_requested.set()
            self.set_state("Ending...")
        return "break"

    def show_options(self, event):
        x = event.x_root if event.num == 3 else self.root.winfo_rootx() + self.root.winfo_width() // 2
        y = event.y_root if event.num == 3 else self.root.winfo_rooty() + self.root.winfo_height() // 2
        try:
            self.options.tk_popup(x, y)
        finally:
            self.options.grab_release()

    def update_startup(self):
        enabled = self.launch_on_sign_in.get()
        try:
            set_startup(enabled)
        except Exception as exc:
            self.launch_on_sign_in.set(not enabled)
            messagebox.showerror("JARVIS startup", str(exc), parent=self.root)

    def close(self):
        self.stop()
        try:
            self.cancel_greeting()
        finally:
            self.root.destroy()

    def poll(self):
        if self.greeting is not None:
            try:
                if self.greeting.WaitUntilDone(0):
                    self.greeting = None
                    self.set_state("Start conversation")
            except Exception:
                self.greeting = None
                self.set_state("Audio unavailable")
        while True:
            try:
                kind, value = self.events.get_nowait()
            except queue.Empty:
                break
            if kind == "finished":
                self.session = None
                self.set_state("Start conversation")
            elif kind == "state" and self.session and not self.session.stop_requested.is_set():
                self.set_state(value)
            elif kind == "error":
                self.set_state("Conversation ended")
                messagebox.showerror("JARVIS Voice", value, parent=self.root)
        if self.speech_started is not None:
            self.draw()
        self.root.after(33, self.poll)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--download-speech", action="store_true")
    args = parser.parse_args()
    if args.download_speech:
        speech_model(local_only=False)
        return
    root = tk.Tk()
    VoiceWindow(root)
    root.mainloop()


if __name__ == "__main__":
    main()
