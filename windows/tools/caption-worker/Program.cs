using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Speech.Recognition;
using System.Text;
using System.Threading;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace XNook.CaptionWorker
{
    /// <summary>
    /// 独立的 Windows 实时字幕工作进程。
    ///
    /// 职责边界：
    /// 1. WASAPI loopback 捕获系统正在播放的声音；
    /// 2. 按能量端点切出短语音片段，避免把整段会议送进识别器；
    /// 3. 用 Windows 已安装的离线听写引擎识别；
    /// 4. 以 JSON Lines 输出给 Tauri。识别音频只写入系统临时目录，并在识别后立即删除。
    /// </summary>
    internal static class Program
    {
        private const int MaxQueuedSegments = 3;
        private static readonly object OutputLock = new object();
        private static readonly ManualResetEvent Stop = new ManualResetEvent(false);
        private static BlockingCollection<string> _segments;
        private static string _tempDirectory;
        private static string _lastText = "";
        private static DateTime _lastTextAt = DateTime.MinValue;
        private static string _locale = "zh-CN";

        private static int Main(string[] args)
        {
            Console.OutputEncoding = Encoding.UTF8;
            if (HasFlag(args, "--devices")) return ListDevices();
            _locale = ReadLocale(args);
            _tempDirectory = Path.Combine(Path.GetTempPath(), "xnook-caption");
            try { if (Directory.Exists(_tempDirectory)) Directory.Delete(_tempDirectory, true); } catch { }
            Directory.CreateDirectory(_tempDirectory);
            _segments = new BlockingCollection<string>(MaxQueuedSegments);

            StartStopReader();

            try
            {
                var capture = new LoopbackSegmenter(_locale, OnSegment, OnStatus, OnError,
                    ResolveDevice(ReadOption(args, "--device")));
                capture.Start();
                Emit("{\"type\":\"ready\",\"locale\":" + Quote(_locale) + ",\"engine\":\"windows-sapi\"}");
                while (!Stop.WaitOne(150)) { }
                capture.Stop();
            }
            catch (Exception error)
            {
                Emit("{\"type\":\"error\",\"message\":" + Quote("无法启动系统音频捕获：" + error.Message) + "}");
                try { Directory.Delete(_tempDirectory, true); } catch { }
                return 2;
            }
            finally
            {
                _segments.CompleteAdding();
            }

            Stop.WaitOne(0);
            try { Directory.Delete(_tempDirectory, true); } catch { }
            return 0;
        }

        private static bool HasFlag(string[] args, string flag)
        {
            foreach (var arg in args) if (arg == flag) return true;
            return false;
        }

        private static string ReadOption(string[] args, string option)
        {
            for (var i = 0; i + 1 < args.Length; i++) if (args[i] == option) return args[i + 1];
            return null;
        }

        private static int ListDevices()
        {
            using (var enumerator = new MMDeviceEnumerator())
            {
                Console.WriteLine("default=" + enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia).FriendlyName);
                foreach (var device in enumerator.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    Console.WriteLine("device=" + device.FriendlyName + " state=" + device.State);
                }
            }
            return 0;
        }

        private static MMDevice ResolveDevice(string name)
        {
            using (var enumerator = new MMDeviceEnumerator())
            {
                if (string.IsNullOrWhiteSpace(name)) return enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                foreach (var device in enumerator.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    if (device.FriendlyName.IndexOf(name, StringComparison.OrdinalIgnoreCase) >= 0) return device;
                }
                throw new InvalidOperationException("找不到音频输出设备：" + name);
            }
        }

        private static string ReadLocale(string[] args)
        {
            for (var i = 0; i + 1 < args.Length; i++)
            {
                if (args[i] == "--locale") return NormalizeLocale(args[i + 1]);
            }
            return "zh-CN";
        }

        private static string NormalizeLocale(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return "zh-CN";
            var normalized = value.Trim().Replace('_', '-');
            if (normalized.Equals("zh", StringComparison.OrdinalIgnoreCase) ||
                normalized.StartsWith("zh-", StringComparison.OrdinalIgnoreCase)) return "zh-CN";
            return "en-US";
        }

        private static void StartStopReader()
        {
            var reader = new Thread(() =>
            {
                try
                {
                    string line;
                    while ((line = Console.In.ReadLine()) != null)
                    {
                        if (line.Trim().Equals("stop", StringComparison.OrdinalIgnoreCase))
                        {
                            Stop.Set();
                            return;
                        }
                    }
                }
                catch { }
                Stop.Set();
            });
            reader.IsBackground = true;
            reader.Start();

            var recognizer = new Thread(RecognizeLoop);
            recognizer.IsBackground = true;
            recognizer.Start();
        }

        private static void RecognizeLoop()
        {
            foreach (var path in _segments.GetConsumingEnumerable())
            {
                try
                {
                    RecognizeFile(path);
                }
                catch (Exception error)
                {
                    Emit("{\"type\":\"error\",\"message\":" + Quote("语音识别失败：" + error.Message) + "}");
                }
                finally
                {
                    try { File.Delete(path); } catch { }
                }
            }
        }

        private static void RecognizeFile(string path)
        {
            var culture = CultureInfo.GetCultureInfo(_locale);
            using (var recognizer = new SpeechRecognitionEngine(culture))
            {
                recognizer.LoadGrammar(new DictationGrammar());
                var phrases = new List<string>();
                var done = new ManualResetEvent(false);
                Exception failure = null;

                recognizer.SpeechRecognized += (sender, args) =>
                {
                    if (args.Result != null && !string.IsNullOrWhiteSpace(args.Result.Text))
                    {
                        // 同一音频片段里 SAPI 可能反复吐出同一短句；只保留连续的
                        // 不同片段，避免字幕行重复闪烁。Confidence 极低的结果
                        // 通常来自噪声，直接丢弃，不把猜测当成会议内容。
                        if (args.Result.Confidence < 0.12f) return;
                        var phrase = args.Result.Text.Trim();
                        lock (phrases)
                        {
                            if (phrases.Count == 0 || phrases[phrases.Count - 1] != phrase) phrases.Add(phrase);
                        }
                    }
                };
                recognizer.RecognizeCompleted += (sender, args) =>
                {
                    if (args.Error != null) failure = args.Error;
                    done.Set();
                };

                recognizer.SetInputToWaveFile(path);
                recognizer.RecognizeAsync(RecognizeMode.Multiple);
                if (!done.WaitOne(TimeSpan.FromSeconds(15)))
                {
                    try { recognizer.RecognizeAsyncCancel(); } catch { }
                }
                if (failure != null) throw failure;

                string text;
                lock (phrases) text = string.Join(_locale.StartsWith("zh", StringComparison.OrdinalIgnoreCase) ? "" : " ", phrases).Trim();
                if (string.IsNullOrWhiteSpace(text)) return;

                var now = DateTime.UtcNow;
                if (text == _lastText && (now - _lastTextAt).TotalSeconds < 12) return;
                _lastText = text;
                _lastTextAt = now;
                Emit("{\"type\":\"line\",\"text\":" + Quote(text) + ",\"engine\":\"windows-sapi\"}");
            }
        }

        private static void OnSegment(string path)
        {
            if (!_segments.TryAdd(path))
            {
                try { File.Delete(path); } catch { }
                OnStatus("识别速度跟不上，已丢弃一段过旧音频。");
            }
        }

        private static void OnStatus(string message)
        {
            Emit("{\"type\":\"status\",\"state\":\"listening\",\"message\":" + Quote(message) + "}");
        }

        private static void OnError(string message)
        {
            Emit("{\"type\":\"error\",\"message\":" + Quote(message) + "}");
        }

        private static void Emit(string json)
        {
            lock (OutputLock)
            {
                try
                {
                    Console.Out.WriteLine(json);
                    Console.Out.Flush();
                }
                catch { }
            }
        }

        private static string Quote(string value)
        {
            if (value == null) return "null";
            var builder = new StringBuilder(value.Length + 2);
            builder.Append('"');
            foreach (var character in value)
            {
                switch (character)
                {
                    case '"': builder.Append("\\\""); break;
                    case '\\': builder.Append("\\\\"); break;
                    case '\r': builder.Append("\\r"); break;
                    case '\n': builder.Append("\\n"); break;
                    case '\t': builder.Append("\\t"); break;
                    default:
                        if (character < ' ') builder.Append("\\u").Append(((int)character).ToString("x4"));
                        else builder.Append(character);
                        break;
                }
            }
            builder.Append('"');
            return builder.ToString();
        }

        /// <summary>
        /// 系统回环捕获 + 端点切分。
        /// 真实句子之间的停顿被当作切段边界；最长 8 秒强制切段，避免长会议拖住识别器。
        /// </summary>
        private sealed class LoopbackSegmenter
        {
            private const double SpeechThreshold = 0.018;
            private const int SpeechStartMs = 120;
            private const int SilenceCutMs = 1200;
            private const int MinimumSegmentMs = 1200;
            private const int MaximumSegmentMs = 8000;
            private const int PreRollMs = 500;

            private readonly WasapiLoopbackCapture _capture;
            private readonly Action<string> _onSegment;
            private readonly Action<string> _onStatus;
            private readonly Action<string> _onError;
            private readonly WaveFormat _pcmFormat;
            private readonly List<short> _preRoll = new List<short>();
            private readonly List<short> _segment = new List<short>();
            private readonly int _preRollCapacity;
            private readonly int _sourceRate;
            private readonly int _channels;
            private readonly object _gate = new object();
            private Timer _flushTimer;
            private DateTime _lastDataAt;
            private bool _started;
            private int _voicedMs;
            private int _silenceMs;
            private int _segmentSamples;

            public LoopbackSegmenter(string locale, Action<string> onSegment, Action<string> onStatus, Action<string> onError, MMDevice device)
            {
                _onSegment = onSegment;
                _onStatus = onStatus;
                _onError = onError;
                _capture = new WasapiLoopbackCapture(device);
                _sourceRate = _capture.WaveFormat.SampleRate;
                _channels = _capture.WaveFormat.Channels;
                if (_capture.WaveFormat.Encoding != WaveFormatEncoding.IeeeFloat)
                {
                    throw new InvalidOperationException("系统回环不是 32 位浮点格式，无法可靠切分。");
                }
                _pcmFormat = new WaveFormat(_sourceRate, 16, _channels);
                _preRollCapacity = _sourceRate * _channels * PreRollMs / 1000;
            }

            public void Start()
            {
                _capture.DataAvailable += OnDataAvailable;
                _capture.RecordingStopped += (sender, args) =>
                {
                    if (args.Exception != null) _onError("音频捕获已停止：" + args.Exception.Message);
                };
                _capture.StartRecording();
                // 系统没有声音时 WASAPI 不会持续交付静音包；必须用计时器补上结束边界，
                // 否则最后一段永远等不到下一次 DataAvailable，字幕就不会上屏。
                _flushTimer = new Timer(FlushIfIdle, null, 200, 200);
                _onStatus("正在监听系统声音。");
            }

            public void Stop()
            {
                if (_flushTimer != null)
                {
                    _flushTimer.Dispose();
                    _flushTimer = null;
                }
                lock (_gate)
                {
                    // 停止捕获时把最后一段也送出去，用户关掉字幕前说的最后一句不应消失。
                    if (_started) CutSegment();
                }
                try { _capture.StopRecording(); } catch { }
                try { _capture.Dispose(); } catch { }
            }

            private void FlushIfIdle(object state)
            {
                lock (_gate)
                {
                    if (!_started) return;
                    if ((DateTime.UtcNow - _lastDataAt).TotalMilliseconds >= SilenceCutMs)
                    {
                        CutSegment();
                    }
                }
            }

            private void OnDataAvailable(object sender, WaveInEventArgs args)
            {
                lock (_gate)
                {
                    _lastDataAt = DateTime.UtcNow;
                    ProcessBuffer(args);
                }
            }

            private void ProcessBuffer(WaveInEventArgs args)
            {
                var buffer = args.Buffer;
                var frames = args.BytesRecorded / 4;
                if (frames <= 0) return;
                var chunkMs = Math.Max(1, frames / Math.Max(1, _channels) * 1000 / Math.Max(1, _sourceRate));
                var peak = 0.0f;
                var samples = new short[frames];
                for (var i = 0; i < frames; i++)
                {
                    var sample = BitConverter.ToSingle(buffer, i * 4);
                    var absolute = Math.Abs(sample);
                    if (absolute > peak) peak = absolute;
                    samples[i] = (short)Math.Max(-32768, Math.Min(32767, sample * 32767.0f));
                }

                if (!_started)
                {
                    if (peak >= SpeechThreshold) _voicedMs += chunkMs;
                    else _voicedMs = 0;
                    AppendPreRoll(samples);
                    if (_voicedMs >= SpeechStartMs)
                    {
                        _started = true;
                        _segment.AddRange(_preRoll);
                        _segmentSamples += _preRoll.Count;
                        _preRoll.Clear();
                        _silenceMs = 0;
                        _onStatus("检测到语音，正在识别。");
                    }
                    return;
                }

                _segment.AddRange(samples);
                _segmentSamples += samples.Length;
                if (peak >= SpeechThreshold) _silenceMs = 0;
                else _silenceMs += chunkMs;

                var durationMs = _segmentSamples / Math.Max(1, _channels) * 1000 / Math.Max(1, _sourceRate);
                if (durationMs >= MinimumSegmentMs &&
                    (_silenceMs >= SilenceCutMs || durationMs >= MaximumSegmentMs))
                {
                    CutSegment();
                }
            }

            private void AppendPreRoll(short[] samples)
            {
                _preRoll.AddRange(samples);
                var overflow = _preRoll.Count - _preRollCapacity;
                if (overflow > 0) _preRoll.RemoveRange(0, overflow);
            }

            private void CutSegment()
            {
                if (_segmentSamples <= 0)
                {
                    ResetSegment();
                    return;
                }
                var path = Path.Combine(_tempDirectory, Guid.NewGuid().ToString("N") + ".wav");
                var bytes = new byte[_segment.Count * 2];
                Buffer.BlockCopy(_segment.ToArray(), 0, bytes, 0, bytes.Length);
                using (var writer = new WaveFileWriter(path, _pcmFormat))
                {
                    writer.Write(bytes, 0, bytes.Length);
                }
                _onSegment(path);
                ResetSegment();
            }

            private void ResetSegment()
            {
                _started = false;
                _voicedMs = 0;
                _silenceMs = 0;
                _segment.Clear();
                _segmentSamples = 0;
                _preRoll.Clear();
            }
        }
    }
}
