# JARVIS Voice for Windows

Have a spoken conversation on your PC. Start one session, speak naturally,
and pause to hear JARVIS answer. Speak again when the status returns to
**Listening**. JARVIS remembers recent turns in that session.

## First run

1. Install [Ollama for Windows](https://ollama.com/download/windows) and open it.
2. Keep the repository in a permanent folder and double-click **Setup Voice.cmd**.
   This downloads Python, the speech recognition dependencies, Whisper Base for
   transcription, and the small Qwen 2.5 1.5B conversation model. Initial setup
   needs internet and several GB of space. The setup script targets 64-bit
   Intel and AMD Windows PCs.
3. Double-click **Start JARVIS.cmd** and click the center circle (or press Enter).
4. Ask "What could I do to plan my morning?" Wait for the reply, then ask
   "Can you make it fit into twenty minutes?"
5. To end the session, click the circle, press Escape, or say "end conversation"
   while Listening. The rings pulse during playback. The microphone closes
   while transcribing, thinking, or speaking.

Right-click the voice window and enable **Start at sign-in** to open it and hear
"What are we doing today?" after Windows sign-in. This replaces the earlier
planner shortcut. Explicitly start a conversation to turn on the microphone.

## Daily plans

Say "Add buy groceries to my plan" or "What's on my plan for today?"
The daily plan is stored in %LOCALAPPDATA%\PersonalJarvis\plan.txt and also
works with **Start Planner.cmd**, the keyboard-driven planner.

Voice input and replies are processed on your PC after setup. Chat requests
go to Ollama on loopback only. Conversation history stays in memory until the
session ends. JARVIS does not write recordings or transcripts to disk.

## If voice does not start

- Open Ollama before starting a conversation. If the local model is missing,
  rerun **Setup Voice.cmd**.
- In Windows **Settings > System > Sound**, test the default microphone and
  speakers. Allow desktop apps to use the microphone in Windows privacy settings.
- The length of a pause, room noise, and PC speed can affect when JARVIS
  recognizes a turn. A headset helps in noisy rooms.

To see launch errors instead of using the windowed launcher, open PowerShell
in the repository and run:

```powershell
.\.venv\Scripts\python.exe .\voice_app.py
```
