namespace Shared.Logging;

public static class Logger
{
    public static void Configure(
        string? logDirectory = null,
        string? fileName = null,
        bool logToConsole = false,
        LogLevel minLevel = LogLevel.Info,
        string? appName = null
    )
        => Log.Configure(logDirectory, fileName, logToConsole, minLevel: minLevel, appName: appName);

    public static void SetLogLevel(LogLevel level) => Log.SetLogLevel(level);

    public static void SetLogDirectory(string? dir, string? appName = null) => Log.SetLogDirectory(dir, appName);

    public static string CurrentLogFilePath => Log.CurrentLogFilePath;

    public static void Flush(int timeoutMs = 2000) => Log.Flush(timeoutMs);

    public static void Trace(string m) => Log.Trace(m);
    public static void Debug(string m) => Log.Debug(m);
    public static void Info(string m) => Log.Info(m);
    public static void Warn(string m) => Log.Warn(m);
    public static void Error(string m) => Log.Error(m);
    public static void Exception(Exception ex) => Log.Exception(ex);
    public static void Exception(string context, Exception? ex) => Log.Exception(context, ex);
}
