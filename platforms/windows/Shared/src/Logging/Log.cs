using System.Collections.Concurrent;
using System.IO.Compression;
using System.Text;


namespace Shared.Logging;

public static class Log
{
    private static readonly object _lock = new();
    private static string _logFilePath = Path.Combine(AppContext.BaseDirectory ?? ".", "ProxyManagerApp.log");
    public static string CurrentLogFilePath => _logFilePath;

    private static bool _logToConsole = false;
    private static long _maxBytes = 5 * 1024 * 1024;
    private static int _maxFiles = 3;
    private static bool _compressRotated = true;
    private static volatile LogLevel _minLevel = LogLevel.Info;

    // ===== Configuration =====
    public static void Configure(
        string? logDirectory = null,
        string? fileName = null,
        bool logToConsole = false,
        long maxBytes = 5 * 1024 * 1024,
        int maxFiles = 3,
        bool compressRotated = true,
        LogLevel minLevel = LogLevel.Info,
        string? appName = null
    )
    {
        _logToConsole = logToConsole;
        _maxBytes = Math.Max(0, maxBytes);
        _maxFiles = Math.Max(1, maxFiles);
        _compressRotated = compressRotated;
        _minLevel = minLevel;

        SetLogDirectory(logDirectory, appName ?? fileName);
    }

    public static void SetLogLevel(LogLevel level) => _minLevel = level;

    public static void SetLogDirectory(string? logDirectory, string? appName = null)
    {
        try
        {
            string dir = string.IsNullOrWhiteSpace(logDirectory)
                ? AppContext.BaseDirectory ?? "."
                : Path.IsPathRooted(logDirectory)
                    ? logDirectory
                    : Path.Combine(AppContext.BaseDirectory ?? ".", logDirectory);

            Directory.CreateDirectory(dir);

            string fileName;
            if (!string.IsNullOrWhiteSpace(appName))
                fileName = $"{appName}.log";
            else
                fileName = Path.GetFileName(_logFilePath);

            _logFilePath = Path.Combine(dir, fileName);
        }
        catch { }
    }

    // ===== API =====
    public static void Trace(string m) => Write(LogLevel.Trace, "TRACE", m);
    public static void Debug(string m) => Write(LogLevel.Debug, "DEBUG", m);
    public static void Info(string m) => Write(LogLevel.Info, "INFO", m);
    public static void Warn(string m) => Write(LogLevel.Warn, "WARN", m);
    public static void Error(string m) => Write(LogLevel.Error, "ERROR", m);
    public static void Exception(Exception ex) =>
        Write(LogLevel.Error, "EX", ex?.ToString() ?? "null");
    public static void Exception(string context, Exception? ex) =>
        Write(LogLevel.Error, "EX", $"{context}: {ex?.ToString() ?? "null"}");

    // ===== Core =====
    // Lines go through a bounded queue to one background writer: callers never block on disk I/O and
    // the file is opened once per batch instead of once per line.
    private static readonly BlockingCollection<string> _queue = new(boundedCapacity: 10000);
    private static readonly object _startLock = new();
    private static Thread? _worker;
    private static int _pending;

    private static void Write(LogLevel level, string levelText, string message)
    {
        // If the minimum level is Off, nothing is written
        if (_minLevel == LogLevel.Off || level < _minLevel)
            return;

        try
        {
            var line = $"[{DateTime.Now:O}] {levelText}: {message}{Environment.NewLine}";
            EnsureWorker();

            Interlocked.Increment(ref _pending);
            if (!_queue.TryAdd(line))
                Interlocked.Decrement(ref _pending); // queue full: drop rather than block the UI

            if (_logToConsole)
                Console.WriteLine(line);
        }
        catch { }
    }

    private static void EnsureWorker()
    {
        if (_worker != null) return;
        lock (_startLock)
        {
            if (_worker != null) return;
            _worker = new Thread(WriterLoop) { IsBackground = true, Name = "LogWriter" };
            _worker.Start();
            AppDomain.CurrentDomain.ProcessExit += (_, _) => Flush();
        }
    }

    private static void WriterLoop()
    {
        var sb = new StringBuilder();
        foreach (var first in _queue.GetConsumingEnumerable())
        {
            sb.Clear().Append(first);
            int count = 1;
            while (sb.Length < 64 * 1024 && _queue.TryTake(out var more))
            {
                sb.Append(more);
                count++;
            }

            try
            {
                lock (_lock)
                {
                    File.AppendAllText(_logFilePath, sb.ToString());
                    RotateIfNeeded();
                }
            }
            catch { }
            finally
            {
                Interlocked.Add(ref _pending, -count);
            }
        }
    }

    /// <summary>Wait (bounded) until everything queued so far is on disk. Call before exit.</summary>
    public static void Flush(int timeoutMs = 2000)
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        while (Volatile.Read(ref _pending) > 0 && sw.ElapsedMilliseconds < timeoutMs)
            Thread.Sleep(10);
    }

    private static void RotateIfNeeded()
    {
        if (_maxBytes <= 0) return;

        var fi = new FileInfo(_logFilePath);
        if (!fi.Exists || fi.Length <= _maxBytes) return;

        string dir = Path.GetDirectoryName(_logFilePath)!;
        string name = Path.GetFileName(_logFilePath);
        string ts = DateTime.Now.ToString("yyyyMMddHHmmss");

        string archived = Path.Combine(dir, _compressRotated ? $"{name}.{ts}.gz" : $"{name}.{ts}");

        try
        {
            if (_compressRotated)
            {
                using var src = File.OpenRead(_logFilePath);
                using var dst = File.Create(archived);
                using var gz = new GZipStream(dst, CompressionLevel.Optimal);
                src.CopyTo(gz);
            }
            else
            {
                File.Move(_logFilePath, archived);
            }

            File.Create(_logFilePath).Dispose();

            var pattern = _compressRotated ? $"{name}.*.gz" : $"{name}.*";
            var files = Directory.GetFiles(dir, pattern)
                .Select(f => new FileInfo(f))
                .OrderByDescending(f => f.CreationTimeUtc)
                .Skip(_maxFiles);

            foreach (var f in files)
                try { f.Delete(); } catch { }
        }
        catch { }
    }
}

