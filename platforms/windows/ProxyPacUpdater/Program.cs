using Shared.Lang;
using System.Diagnostics.Eventing.Reader;
using Shared.Logging;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

namespace ProxyPacUpdater
{
    internal static class Program
    {
        private static Mutex? _updaterMutex;

        [STAThread]
        static void Main(string[] args)
        {
            // Same token protector as the app, set before config is first read.
            ConfigManager.Protector = new DpapiSecretProtector();
            // This process often ends via Environment.Exit; make sure debounced saves reach disk.
            AppDomain.CurrentDomain.ProcessExit += (_, _) => ConfigManager.Flush();

            Logger.Configure(
                logDirectory: string.IsNullOrWhiteSpace(UpdaterSettings.LogDir)
                    ? ConfigPaths.LogsDir
                    : UpdaterSettings.LogDir,
                fileName: "ProxyManagerApp_Updater",
                logToConsole: true,
                minLevel: UpdaterSettings.LogLevel
            );

            string mutexName = "Global\\ProxyPacUpdaterMutex";
            bool createdNew;
            _updaterMutex = new Mutex(true, mutexName, out createdNew);
            if (!createdNew)
            {
                Info("Another updater instance is already running. Exiting.");
                return;
            }

            Info("Application started");

            if (args.Contains("--replace"))
            {
                ReplaceMode.Run(args);
                return;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            // CJK-preferring default for all updater dialogs / MessageBox
            UiFont.SetApplicationDefault();

            try
            {
                var _lang = ConfigManager.Current.App.Lang ?? "en-US";
                Debug($"Applying language from settings: {_lang}");
                LanguageManager.ChangeLanguage(_lang);
            }
            catch { /* ignore if settings not available */ }

            string? targetExe = GetArg("--target", args);
            string? currentVersion = VersionHelper.ParseVersionStringSafe(
                GetArg("--version", args)
            );
            bool forceShow = args.Contains("--force");

            Info($"targetExe: {targetExe}");
            Info($"currentVersion: {currentVersion}");
            Info($"forceShow: {forceShow}");

            if (string.IsNullOrEmpty(targetExe) || string.IsNullOrEmpty(currentVersion))
            {
                MessageBox.Show(
                    Strings.Msg_Updater_Usage,
                    Strings.Title_Update
                );
                return;
            }

            Application.Run(new BootstrapContext(targetExe, currentVersion, forceShow));
        }

        [System.Runtime.InteropServices.DllImport("kernel32.dll")]
        private static extern bool AllocConsole();

        private static string? GetArg(string key, string[] args)
        {
            for (int i = 0; i < args.Length - 1; i++)
                if (args[i] == key)
                    return args[i + 1];
            return null;
        }

        internal sealed class BootstrapContext : ApplicationContext
        {
            private readonly InvisibleWindow _owner;
            private readonly string _targetExe;
            private readonly string _currentVer;
            private readonly bool _forceShow;

            public BootstrapContext(string targetExe, string currentVer, bool forceShow)
            {
                _targetExe = targetExe;
                _currentVer = currentVer;
                _forceShow = forceShow;

                _owner = new InvisibleWindow();

                var t = new System.Windows.Forms.Timer();
                t.Interval = 1;
                t.Tick += async (s, e) =>
                {
                    t.Stop();
                    t.Dispose();
                    await StartAsync();
                };
                t.Start();
            }

            private async Task StartAsync()
            {
                try
                {
                    if (UpdaterSettings.AutoUpdate && !_forceShow)
                    {
                        await UpdateService.CheckAndUpdateAsync(false, null);
                        return;
                    }

                    await UpdateService.CheckAndUpdateFromUIAsync(_forceShow, _owner);
                }
                catch (Exception ex)
                {
                    MessageBox.Show(ex.ToString(), Strings.Title_Error);
                }
                finally
                {
                    try { _owner.Dispose(); } catch { }
                    ExitThread();
                }
            }

            private sealed class InvisibleWindow : NativeWindow, IWin32Window, IDisposable
            {
                public InvisibleWindow()
                {
                    var cp = new CreateParams();
                    const int HWND_MESSAGE = -3;
                    cp.Parent = new IntPtr(HWND_MESSAGE);
                    cp.Width = 1;
                    cp.Height = 1;
                    CreateHandle(cp);
                }

                IntPtr IWin32Window.Handle => Handle;

                public void Dispose()
                {
                    try { DestroyHandle(); } catch { }
                }
            }
        }

        internal static class ReplaceMode
        {
            public static void Run(string[] args)
            {
                string targetExe = GetArg("--target", args)!;
                string sourceDir = GetArg("--source", args)!;

                string targetDir = System.IO.Path.GetDirectoryName(targetExe)!;
                string processName = System.IO.Path.GetFileNameWithoutExtension(targetExe);

                while (System.Diagnostics.Process.GetProcessesByName(processName).Length > 0)
                    System.Threading.Thread.Sleep(300);

                foreach (
                    var src in System.IO.Directory.GetFiles(
                        sourceDir,
                        "*",
                        System.IO.SearchOption.AllDirectories
                    )
                )
                {
                    string relative = System.IO.Path.GetRelativePath(sourceDir, src);
                    string dst = System.IO.Path.Combine(targetDir, relative);
                    System.IO.Directory.CreateDirectory(System.IO.Path.GetDirectoryName(dst)!);
                    System.IO.File.Copy(src, dst, overwrite: true);
                }

                System.Diagnostics.Process.Start(
                    new System.Diagnostics.ProcessStartInfo
                    {
                        FileName = targetExe,
                        UseShellExecute = true,
                    }
                );
            }

            private static string? GetArg(string key, string[] args)
            {
                for (int i = 0; i < args.Length - 1; i++)
                    if (args[i] == key)
                        return args[i + 1];
                return null;
            }
        }
    }
}
