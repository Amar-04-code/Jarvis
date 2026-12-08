using System;
using System.Collections.Concurrent;
using System.Globalization;
using System.Speech.Recognition;

namespace PersonalJarvis
{
    public sealed class Microphone : IDisposable
    {
        private readonly SpeechRecognitionEngine engine;
        private readonly ConcurrentQueue<string> commands = new ConcurrentQueue<string>();

        public Microphone(string[] phrases)
        {
            foreach (RecognizerInfo recognizer in SpeechRecognitionEngine.InstalledRecognizers())
            {
                if (recognizer.Culture.TwoLetterISOLanguageName != "en") continue;
                engine = new SpeechRecognitionEngine(recognizer.Id);
                try
                {
                    var builder = new GrammarBuilder { Culture = recognizer.Culture };
                    builder.Append(new Choices(phrases));
                    engine.LoadGrammar(new Grammar(builder));
                    engine.SetInputToDefaultAudioDevice();
                    engine.SpeechRecognized += OnRecognized;
                    engine.RecognizeAsync(RecognizeMode.Multiple);
                    return;
                }
                catch
                {
                    engine.Dispose();
                    throw;
                }
            }
            throw new InvalidOperationException("No Windows desktop English speech recognizer is installed.");
        }

        private void OnRecognized(object sender, SpeechRecognizedEventArgs e)
        {
            if (e.Result.Confidence >= 0.72f)
                commands.Enqueue(e.Result.Text);
        }

        public string TakeCommand()
        {
            string command;
            return commands.TryDequeue(out command) ? command : null;
        }

        public void Dispose()
        {
            engine.SpeechRecognized -= OnRecognized;
            engine.Dispose();
        }
    }
}
