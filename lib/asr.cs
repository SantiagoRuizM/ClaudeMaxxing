// Speech to text on this PC, with Telegram's TinyASR (asr\tinyasr.dll, built by tools\build-tinyasr.ps1): nothing that is
// said leaves it. Compiled together with whisper.cs into one DLL (lib\whisper.ps1, Import-WhisperNative); C# 5, ASCII.
// Maxx Whisper hears both sides of a call with LocalStream, the phone's dictation goes through Dictation, and
// AudioTranscript writes what a recording says.
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace ClaudeWhisper
{
    // Something that turns 16 kHz mono 16-bit audio into text: LocalStream here, SttStream (Claude's service) in whisper.cs.
    public abstract class SpeechStream
    {
        public volatile bool Connected;
        protected readonly object gate = new object();
        readonly Stopwatch textClock = Stopwatch.StartNew();
        long textChangedAt;
        long runStartedAt = -1;           // when this side started its current stretch of continuous text

        public abstract void Start();
        public abstract void Push(byte[] chunk);
        public abstract void Stop();

        // With the lock taken.
        protected void TextChanged()
        {
            long now = textClock.ElapsedMilliseconds;
            if (runStartedAt < 0 || now - textChangedAt > 2000) runStartedAt = now;
            textChangedAt = now;
        }

        // Milliseconds since this side's transcript last changed (someone is talking right now when small).
        public long MsSinceText
        {
            get { lock (gate) { return textChangedAt == 0 ? long.MaxValue : textClock.ElapsedMilliseconds - textChangedAt; } }
        }

        // How long this side has been producing text without a 2 s break (long when music with lyrics plays).
        public long MsTalking
        {
            get
            {
                lock (gate)
                {
                    if (runStartedAt < 0 || textClock.ElapsedMilliseconds - textChangedAt > 2000) return 0;
                    return textClock.ElapsedMilliseconds - runStartedAt;
                }
            }
        }
    }

    static class TinyAsr
    {
        const string Dll = "tinyasr";
        const CallingConvention C = CallingConvention.Cdecl;
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] internal static extern IntPtr LoadLibrary(string path);
        [DllImport(Dll, CallingConvention = C)] internal static extern IntPtr tinyasr_load_file(byte[] asr, byte[] vad, byte[] err, UIntPtr errLen);
        [DllImport(Dll, CallingConvention = C)] internal static extern void tinyasr_free(IntPtr m);
        [DllImport(Dll, CallingConvention = C)] internal static extern void tinyasr_set_threads(IntPtr m, uint threads);
        [DllImport(Dll, CallingConvention = C)] internal static extern IntPtr tinyasr_session_new(IntPtr m, byte[] lang, IntPtr clock, uint beam, int lowCpu, byte[] err, UIntPtr errLen);
        [DllImport(Dll, CallingConvention = C)] internal static extern IntPtr tinyasr_session_push(IntPtr s, float[] pcm, UIntPtr n);
        [DllImport(Dll, CallingConvention = C)] internal static extern IntPtr tinyasr_session_finish(IntPtr s);
        [DllImport(Dll, CallingConvention = C)] internal static extern void tinyasr_session_set_context(IntPtr s, byte[] title, IntPtr description, IntPtr caption, float score);
        [DllImport(Dll, CallingConvention = C)] internal static extern void tinyasr_session_free(IntPtr s);
        [DllImport(Dll, CallingConvention = C)] internal static extern IntPtr tinylid_load(byte[] model, UIntPtr n);
        [DllImport(Dll, CallingConvention = C)] internal static extern void tinylid_free(IntPtr m);
        [DllImport(Dll, CallingConvention = C)] internal static extern int tinylid_set_vad(IntPtr m, byte[] vad, UIntPtr n);
        [DllImport(Dll, CallingConvention = C)] internal static extern int tinylid_detect(IntPtr m, float[] pcm, UIntPtr n, byte[] candidates, byte[] lang, UIntPtr langLen, out float p);
        [DllImport(Dll, CallingConvention = C)] internal static extern long tinylid_speech(IntPtr m, float[] pcm, UIntPtr n, float[] speech);

        internal static byte[] Utf8(string text) { return Encoding.UTF8.GetBytes((text ?? "") + "\0"); }

        internal static string Text(IntPtr p)
        {
            if (p == IntPtr.Zero) return "";
            int n = 0;
            while (Marshal.ReadByte(p, n) != 0) n++;
            var bytes = new byte[n];
            Marshal.Copy(p, bytes, 0, n);
            return Encoding.UTF8.GetString(bytes);
        }

        internal static string Text(byte[] buffer) { return Encoding.UTF8.GetString(buffer, 0, Math.Max(0, Array.IndexOf(buffer, (byte)0))); }
    }

    // The model files: downloaded once from Telegram's repository, checked by hash, loaded when someone listens and let go
    // of 5 minutes after the last one stopped (about 100 MB each pack).
    public static class SpeechModels
    {
        public const string Revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239";
        public static string BaseUrl = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/" + Revision + "/models/";
        public const string Languages = "es,en,pt,it,fr,de";
        const string Vad = "silero_vad.onnx", Lid = "tinylid.bin";

        // File, languages, size and SHA-256 of its .gz.
        static readonly string[][] files = {
            new[] { "en-es-it-pt.tzf", "en,es,it,pt", "32201841", "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20" },
            new[] { "fr-de.tzf", "fr,de", "32274593", "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226" },
            new[] { Vad, "", "1936861", "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13" },
            new[] { Lid, "", "3877996", "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876" }
        };

        static readonly object gate = new object();
        static readonly Dictionary<string, IntPtr> packs = new Dictionary<string, IntPtr>();
        static IntPtr lid;
        static string folder;
        static int users;
        static readonly Stopwatch idle = new Stopwatch();
        static System.Threading.Timer sweep;

        public static bool Supports(string language) { return Array.IndexOf(Languages.Split(','), language) >= 0; }

        public static bool Ready(string modelFolder)
        {
            foreach (string[] f in files) if (!File.Exists(Path.Combine(modelFolder, f[0]))) return false;
            return true;
        }

        // Throws when this PC can't run it (the DLL is x64 only).
        public static void Setup(string dll, string modelFolder)
        {
            lock (gate)
            {
                if (folder == null && TinyAsr.LoadLibrary(dll) == IntPtr.Zero)
                    throw new DllNotFoundException("tinyasr.dll: " + new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()).Message);
                folder = modelFolder;
            }
        }

        internal static void Enter() { lock (gate) { users++; idle.Reset(); } }

        internal static void Leave()
        {
            lock (gate)
            {
                users--;
                idle.Restart();
                if (sweep == null) sweep = new System.Threading.Timer(delegate { Unload(300000); }, null, 60000, 60000);
            }
        }

        public static void Unload(int idleMs)
        {
            lock (gate)
            {
                if (users > 0 || idle.ElapsedMilliseconds < idleMs) return;
                foreach (IntPtr m in packs.Values) TinyAsr.tinyasr_free(m);
                packs.Clear();
                if (lid != IntPtr.Zero) TinyAsr.tinylid_free(lid);
                lid = IntPtr.Zero;
            }
        }

        internal static IntPtr PackFor(string language)
        {
            foreach (string[] f in files)
            {
                if (Array.IndexOf(f[1].Split(','), language) < 0) continue;
                lock (gate)
                {
                    IntPtr m;
                    if (packs.TryGetValue(f[0], out m)) return m;
                    if (folder == null) throw new InvalidOperationException("no speech models");
                    var err = new byte[512];
                    m = TinyAsr.tinyasr_load_file(TinyAsr.Utf8(Path.Combine(folder, f[0])), TinyAsr.Utf8(Path.Combine(folder, Vad)), err, (UIntPtr)err.Length);
                    if (m == IntPtr.Zero) throw new InvalidDataException(f[0] + ": " + TinyAsr.Text(err));
                    TinyAsr.tinyasr_set_threads(m, 2);
                    packs[f[0]] = m;
                    return m;
                }
            }
            throw new ArgumentException("language " + language);
        }

        static IntPtr LanguageModel()
        {
            lock (gate)
            {
                if (lid != IntPtr.Zero) return lid;
                byte[] model = File.ReadAllBytes(Path.Combine(folder, Lid)), vad = File.ReadAllBytes(Path.Combine(folder, Vad));
                lid = TinyAsr.tinylid_load(model, (UIntPtr)model.Length);
                if (lid == IntPtr.Zero) throw new InvalidDataException(Lid);
                TinyAsr.tinylid_set_vad(lid, vad, (UIntPtr)vad.Length);
                return lid;
            }
        }

        // How many of the samples are speech.
        internal static long Speech(float[] pcm, int n) { return TinyAsr.tinylid_speech(LanguageModel(), pcm, (UIntPtr)n, new float[n]); }

        // The language spoken, among the ones the packs have; null with no speech.
        internal static string Detect(float[] pcm, int n, out float p)
        {
            var lang = new byte[32];
            return TinyAsr.tinylid_detect(LanguageModel(), pcm, (UIntPtr)n, TinyAsr.Utf8(Languages), lang, (UIntPtr)lang.Length, out p) == 1 ? TinyAsr.Text(lang) : null;
        }

        // ---- download

        static int downloading;
        public static volatile int Percent;       // of the download under way
        public static volatile string DownloadError;
        public static bool Downloading { get { return downloading != 0; } }

        // In the background, one at a time; a file appears in the folder only whole and with the expected hash.
        public static void Download(string modelFolder)
        {
            if (Interlocked.Exchange(ref downloading, 1) != 0) return;
            Percent = 0;
            DownloadError = null;
            var thread = new Thread(delegate()
            {
                try { DownloadAll(modelFolder); }
                catch (Exception e) { DownloadError = e.Message; }
                finally { Interlocked.Exchange(ref downloading, 0); }
            });
            thread.IsBackground = true;
            thread.Start();
        }

        static void DownloadAll(string modelFolder)
        {
            Directory.CreateDirectory(modelFolder);
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            long total = 0, got = 0;
            foreach (string[] f in files) total += long.Parse(f[2]);
            foreach (string[] f in files)
            {
                string path = Path.Combine(modelFolder, f[0]);
                if (File.Exists(path)) { got += long.Parse(f[2]); continue; }
                string part = path + "." + Process.GetCurrentProcess().Id + ".part";
                try
                {
                    using (var sha = SHA256.Create())
                    {
                        WebRequest request = WebRequest.Create(BaseUrl + f[0] + ".gz");
                        request.Timeout = 30000;
                        using (WebResponse response = request.GetResponse())
                        using (Stream from = response.GetResponseStream())
                        using (var to = File.Create(part + ".gz"))
                        {
                            if (from.CanTimeout) from.ReadTimeout = 30000;
                            var buffer = new byte[81920];
                            int n;
                            while ((n = from.Read(buffer, 0, buffer.Length)) > 0)
                            {
                                to.Write(buffer, 0, n);
                                sha.TransformBlock(buffer, 0, n, null, 0);
                                got += n;
                                Percent = (int)Math.Min(99, got * 100 / total);
                            }
                        }
                        sha.TransformFinalBlock(new byte[0], 0, 0);
                        if (BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant() != f[3]) throw new InvalidDataException(f[0] + ": wrong hash");
                    }
                    using (var zip = new GZipStream(File.OpenRead(part + ".gz"), CompressionMode.Decompress))
                    using (var to = File.Create(part)) zip.CopyTo(to);
                    // Another process may have just finished the same one.
                    if (!File.Exists(path)) File.Move(part, path);
                }
                finally
                {
                    foreach (string left in new[] { part, part + ".gz" }) try { File.Delete(left); } catch (IOException) { }
                }
            }
            Percent = 100;
        }
    }

    // One live stream of speech. It tells emit(kind, text): interim (the open words, again each time they change; empty when
    // they turned out to be nothing), final (words that no longer change), status and error.
    public sealed class LocalStream : SpeechStream
    {
        const int Rate = 16000;
        const float TermScore = 2.5f;     // how hard the terms are favoured: 2 still missed PostgreSQL with noise
        readonly Action<string, string> emit;
        readonly string terms;
        readonly bool call;               // a call: any language, and its audio can stop coming while nothing plays
        readonly BlockingCollection<byte[]> audio = new BlockingCollection<byte[]>(new ConcurrentQueue<byte[]>());
        readonly JavaScriptSerializer json = new JavaScriptSerializer();
        string language;
        volatile bool running;
        Thread thread;
        IntPtr session;
        string shown = "";
        long taken, changedAt;            // samples heard, and when the text last changed

        // TinyASR hears one language per session and writes nothing of another: the audio since the last final words is kept,
        // to tell its language and to start over in it.
        readonly float[] held = new float[30 * Rate];
        int heldCount, checkedAt;
        long heldFrom;                    // where held starts, in the session's samples
        bool settled;

        public LocalStream(string language, string terms, bool call, Action<string, string> emit)
        {
            this.language = SpeechModels.Supports(language) ? language : "es";
            this.terms = terms ?? "";
            this.call = call;
            this.emit = emit;
        }

        // Milliseconds of audio since the text last changed (since the start, with no text yet).
        public long QuietMs { get { lock (gate) { return (taken - changedAt) * 1000 / Rate; } } }

        public override void Start()
        {
            if (running) return;
            running = true;
            thread = new Thread(Run);
            thread.IsBackground = true;
            thread.Start();
        }

        public override void Push(byte[] chunk)
        {
            if (!running) return;
            audio.Add(chunk);
            // A PC too busy to keep up loses the oldest seconds of a call rather than falling further behind.
            byte[] dropped;
            while (call && audio.Count > 100 && audio.TryTake(out dropped)) { }
        }

        internal int Waiting { get { return audio.Count; } }
        internal bool Running { get { return running; } }

        // What was already said is still transcribed; status "stopped" comes last.
        public void End() { running = false; }

        public override void Stop()
        {
            End();
            if (thread != null) thread.Join(4000);
            thread = null;
        }

        static float[] Samples(byte[] pcm)
        {
            var x = new float[pcm.Length / 2];
            for (int i = 0; i < x.Length; i++) x[i] = (short)(pcm[2 * i] | pcm[2 * i + 1] << 8) / 32768f;
            return x;
        }

        void Run()
        {
            var waiting = Stopwatch.StartNew();
            SpeechModels.Enter();
            try
            {
                Open(language);
                Connected = true;
                emit("status", "open");
                while (running || audio.Count > 0)
                {
                    byte[] chunk;
                    if (audio.TryTake(out chunk, 200)) { waiting.Restart(); Hear(Samples(chunk)); }
                    // The speakers send nothing while nothing plays: that is the silence that ends a sentence.
                    else if (call) { if (shown.Length > 0) Hear(new float[Rate / 5]); }
                    else if (waiting.ElapsedMilliseconds > 30000) running = false;  // the phone is gone
                }
                Read(TinyAsr.tinyasr_session_finish(session));
            }
            catch (Exception e) { running = false; emit("error", "local " + e.Message); }
            finally
            {
                Connected = false;
                if (session != IntPtr.Zero) TinyAsr.tinyasr_session_free(session);
                session = IntPtr.Zero;
                SpeechModels.Leave();
                emit("status", "stopped");
            }
        }

        void Open(string lang)
        {
            var err = new byte[512];
            IntPtr s = TinyAsr.tinyasr_session_new(SpeechModels.PackFor(lang), TinyAsr.Utf8(lang), IntPtr.Zero, 0, 1, err, (UIntPtr)err.Length);
            if (s == IntPtr.Zero) throw new InvalidOperationException(TinyAsr.Text(err));
            if (terms.Length > 0) TinyAsr.tinyasr_session_set_context(s, TinyAsr.Utf8(terms.Replace(",", ", ")), IntPtr.Zero, IntPtr.Zero, TermScore);
            if (session != IntPtr.Zero) TinyAsr.tinyasr_session_free(session);
            session = s;
            language = lang;
        }

        void Hear(float[] x)
        {
            lock (gate) { taken += x.Length; }
            if (call) Hold(x);
            Read(TinyAsr.tinyasr_session_push(session, x, (UIntPtr)x.Length));
            if (call && !settled && heldCount - checkedAt >= Rate / 2) CheckLanguage();
        }

        void Hold(float[] x)
        {
            if (heldCount + x.Length > held.Length) Drop(Math.Max(10 * Rate, x.Length));
            Array.Copy(x, 0, held, heldCount, x.Length);
            heldCount += x.Length;
        }

        void Drop(int n)
        {
            n = Math.Min(n, heldCount);
            Array.Copy(held, n, held, 0, heldCount - n);
            heldCount -= n;
            heldFrom += n;
            checkedAt = Math.Max(0, checkedAt - n);
        }

        // From 1 s of speech on, until it is clear or 3 s were heard.
        void CheckLanguage()
        {
            checkedAt = heldCount;
            long speech = SpeechModels.Speech(held, heldCount);
            if (speech < Rate)
            {
                if (speech == 0 && heldCount > 4 * Rate) Drop(heldCount - Rate);
                return;
            }
            float p;
            string spoken = SpeechModels.Detect(held, heldCount, out p);
            if (spoken != null && spoken != language && p >= 0.6f)
            {
                Open(spoken);
                emit("status", "language " + spoken);
                heldFrom = 0;
                settled = true;
                var again = new float[heldCount];
                Array.Copy(held, again, heldCount);
                Read(TinyAsr.tinyasr_session_push(session, again, (UIntPtr)again.Length));
            }
            else if (speech >= 3 * Rate) settled = true;
        }

        static string Join(object words, string before)
        {
            var text = new StringBuilder(before);
            foreach (object w in (System.Collections.IEnumerable)words)
            {
                string t = Convert.ToString(((Dictionary<string, object>)w)["text"]).Trim();
                if (t.Length > 0) text.Append(text.Length > 0 ? " " : "").Append(t);
            }
            return text.ToString();
        }

        void Read(IntPtr answer)
        {
            string text = TinyAsr.Text(answer);
            if (text.Length < 3) return;
            foreach (object item in json.Deserialize<object[]>(text))
            {
                var e = (Dictionary<string, object>)item;
                string type = e["type"] as string;
                if (type == "commit")
                {
                    var words = (System.Collections.IList)e["words"];
                    string said = Join(words, "");
                    if (said.Length == 0) continue;
                    lock (gate) { if (said != shown) { TextChanged(); changedAt = taken; } }
                    shown = "";
                    emit("final", said);
                    if (!call) continue;
                    double end = Convert.ToDouble(((Dictionary<string, object>)words[words.Count - 1])["end"]);
                    Drop((int)Math.Max(0, Math.Min(heldCount, (long)(end * Rate) - heldFrom)));
                    settled = false;
                    checkedAt = 0;
                }
                else if (type == "partial")
                {
                    string open = Join(e["tail"], Join(e["open"], ""));
                    if (open == shown) continue;
                    lock (gate) { if (open.Length > 0) { TextChanged(); changedAt = taken; } }
                    shown = open;
                    emit("interim", open);
                }
            }
        }
    }

    // What someone dictates to the phone (lib\mobile.ps1, /hear): it sends the microphone in numbered pieces and gets back what
    // is understood so far.
    public sealed class Dictation
    {
        static readonly ConcurrentDictionary<string, Dictation> all = new ConcurrentDictionary<string, Dictation>();
        readonly LocalStream stream;
        readonly object gate = new object();
        readonly Stopwatch age = Stopwatch.StartNew();
        string said = "", open = "", error = "";
        int last = -1;
        volatile bool done;

        Dictation(string language, string terms)
        {
            stream = new LocalStream(language, terms, false, delegate(string kind, string text)
            {
                lock (gate)
                {
                    if (kind == "interim") open = text;
                    else if (kind == "final") { said = (said + " " + text).Trim(); open = ""; }
                    else if (kind == "error") error = text;
                }
                if (kind == "status" && text == "stopped") done = true;
            });
            stream.Start();
        }

        // Null when there is none with that id (the tray started again since).
        public static Dictation Find(string id) { Dictation d; return all.TryGetValue(id, out d) ? d : null; }

        // Those of over 10 minutes are forgotten.
        public static Dictation Begin(string id, string language, string terms)
        {
            foreach (var pair in all)
            {
                Dictation old;
                if (pair.Value.age.ElapsedMilliseconds > 600000 && all.TryRemove(pair.Key, out old)) old.stream.End();
            }
            return all[id] = new Dictation(language, terms);
        }

        // A piece that arrives twice (the phone got no answer and sent it again) counts once.
        public void Take(int number, byte[] pcm, bool end)
        {
            if (number > last)
            {
                last = number;
                if (pcm != null && pcm.Length > 1) stream.Push(pcm);
            }
            if (end) stream.End();
        }

        public string Said { get { lock (gate) { return said; } } }
        public string Open { get { lock (gate) { return open; } } }
        public string Error { get { lock (gate) { return error; } } }
        public bool Done { get { return done; } }
        public long QuietMs { get { return stream.QuietMs; } }
    }

    // ---- what a recording says (Media Foundation reads it: mp4, m4a, mp3, wav, webm...)

    [ComImport, Guid("44ae0fa8-ea31-4109-8d2e-4cae4997c555"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaType
    {
        // IMFAttributes, in vtable order; only the setters used here have their real signature.
        void GetItem(); void GetItemType(); void CompareItem(); void Compare(); void GetUINT32(); void GetUINT64(); void GetDouble();
        void GetGUID(); void GetStringLength(); void GetString(); void GetAllocatedString(); void GetBlobSize(); void GetBlob();
        void GetAllocatedBlob(); void GetUnknown(); void SetItem(); void DeleteItem(); void DeleteAllItems();
        void SetUINT32([In] ref Guid key, int value);
        void SetUINT64(); void SetDouble();
        void SetGUID([In] ref Guid key, [In] ref Guid value);
    }

    [ComImport, Guid("045FA593-8799-42b8-BC8D-8968C6453507"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaBuffer
    {
        void Lock(out IntPtr buffer, out int maxLength, out int currentLength);
        void Unlock();
    }

    [ComImport, Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSample
    {
        void GetItem(); void GetItemType(); void CompareItem(); void Compare(); void GetUINT32(); void GetUINT64(); void GetDouble();
        void GetGUID(); void GetStringLength(); void GetString(); void GetAllocatedString(); void GetBlobSize(); void GetBlob();
        void GetAllocatedBlob(); void GetUnknown(); void SetItem(); void DeleteItem(); void DeleteAllItems(); void SetUINT32();
        void SetUINT64(); void SetDouble(); void SetGUID(); void SetString(); void SetBlob(); void SetUnknown(); void LockStore();
        void UnlockStore(); void GetCount(); void GetItemByIndex(); void CopyAllItems();
        void GetSampleFlags(); void SetSampleFlags(); void GetSampleTime(); void SetSampleTime(); void GetSampleDuration();
        void SetSampleDuration(); void GetBufferCount(); void GetBufferByIndex();
        void ConvertToContiguousBuffer(out IMFMediaBuffer buffer);
    }

    [ComImport, Guid("70ae66f2-c809-4e4f-8915-bdcb406b7993"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSourceReader
    {
        void GetStreamSelection();
        void SetStreamSelection(int stream, bool selected);
        void GetNativeMediaType(); void GetCurrentMediaType();
        void SetCurrentMediaType(int stream, IntPtr reserved, IMFMediaType type);
        void SetCurrentPosition();
        void ReadSample(int stream, int flags, out int actualStream, out int streamFlags, out long time, out IMFSample sample);
    }

    // Claude reads text, not sound: a screen recording or an audio file gets its transcript in a text file.
    public sealed class AudioTranscript
    {
        [DllImport("mfplat.dll")] static extern int MFStartup(int version, int flags);
        [DllImport("mfplat.dll")] static extern int MFCreateMediaType(out IMFMediaType type);
        [DllImport("mfreadwrite.dll", CharSet = CharSet.Unicode)] static extern int MFCreateSourceReaderFromURL(string url, IntPtr attributes, out IMFSourceReader reader);

        public readonly string TextFile;
        public volatile string Text;      // null until it is done
        public volatile string Error;
        public bool Done { get { return Text != null; } }

        // In the background. The file appears whole, at the end, and only if somebody speaks.
        public AudioTranscript(string media, string textFile, string language, string terms)
        {
            TextFile = textFile;
            var thread = new Thread(delegate()
            {
                var lines = new List<string>();
                var over = new ManualResetEvent(false);
                try
                {
                    var stream = new LocalStream(language, terms, true, delegate(string kind, string text)
                    {
                        if (kind == "final") lines.Add(text);
                        else if (kind == "error") Error = text;
                        else if (kind == "status" && text == "stopped") over.Set();
                    });
                    stream.Start();
                    try { Decode(media, stream); } finally { stream.End(); over.WaitOne(); }
                    if (lines.Count > 0)
                    {
                        File.WriteAllLines(textFile + ".part", lines, new UTF8Encoding(false));
                        File.Move(textFile + ".part", textFile);
                    }
                }
                catch (Exception e) { Error = e.Message; }
                Text = string.Join("\n", lines);
            });
            thread.IsBackground = true;
            thread.SetApartmentState(ApartmentState.MTA);
            thread.Priority = ThreadPriority.BelowNormal;
            thread.Start();
        }

        static void Decode(string media, LocalStream stream)
        {
            const int audio = unchecked((int)0xFFFFFFFD), all = unchecked((int)0xFFFFFFFE);
            Marshal.ThrowExceptionForHR(MFStartup(0x20070, 0));
            IMFSourceReader reader;
            Marshal.ThrowExceptionForHR(MFCreateSourceReaderFromURL(media, IntPtr.Zero, out reader));
            try
            {
                Guid major = new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f"), sound = new Guid("73647561-0000-0010-8000-00AA00389B71"),
                    subtype = new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5"), pcm = new Guid("00000001-0000-0010-8000-00AA00389B71"),
                    channels = new Guid("37e48bf5-645e-4c5b-89de-ada9e29b696a"), rate = new Guid("5faeeae7-0290-4c31-9e8a-c534f68d9dba"),
                    bits = new Guid("f2deb57f-40fa-4764-aa33-ed4f2d1ff669"), align = new Guid("322de230-9eeb-43bd-ab7a-ff412251541d"),
                    perSecond = new Guid("1aab75c8-cfef-451c-ab95-ac034b8e1731");
                IMFMediaType type;
                Marshal.ThrowExceptionForHR(MFCreateMediaType(out type));
                type.SetGUID(ref major, ref sound);
                type.SetGUID(ref subtype, ref pcm);
                type.SetUINT32(ref channels, 1);
                type.SetUINT32(ref rate, 16000);
                type.SetUINT32(ref bits, 16);
                type.SetUINT32(ref align, 2);
                type.SetUINT32(ref perSecond, 32000);
                reader.SetStreamSelection(all, false);
                reader.SetStreamSelection(audio, true);
                reader.SetCurrentMediaType(audio, IntPtr.Zero, type);
                while (true)
                {
                    int actual, flags;
                    long time;
                    IMFSample sample;
                    reader.ReadSample(audio, 0, out actual, out flags, out time, out sample);
                    if (sample != null)
                    {
                        IMFMediaBuffer buffer;
                        sample.ConvertToContiguousBuffer(out buffer);
                        IntPtr p;
                        int max, length;
                        buffer.Lock(out p, out max, out length);
                        var bytes = new byte[length];
                        Marshal.Copy(p, bytes, 0, length);
                        buffer.Unlock();
                        Marshal.ReleaseComObject(buffer);
                        Marshal.ReleaseComObject(sample);
                        // In pieces of 100 ms, as the microphone's, and never far ahead of what is being written.
                        for (int at = 0; at < length; at += 3200)
                        {
                            var piece = new byte[Math.Min(3200, length - at)];
                            Buffer.BlockCopy(bytes, at, piece, 0, piece.Length);
                            stream.Push(piece);
                        }
                        while (stream.Waiting > 40 && stream.Running) Thread.Sleep(5);
                    }
                    if ((flags & 3) != 0) return;
                }
            }
            finally { Marshal.ReleaseComObject(reader); }
        }
    }
}
