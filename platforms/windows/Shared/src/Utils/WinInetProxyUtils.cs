using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace Shared.Utils
{
    /// <summary>
    /// WinINet system proxy — structured like v2rayN's ProxySettingWindows.
    /// One call per connection: FLAGS + proxy settings.
    /// </summary>
    public static class WinInetProxyUtils
    {
        private const int INTERNET_OPTION_PER_CONNECTION_OPTION = 75;
        private const int INTERNET_OPTION_SETTINGS_CHANGED = 39;
        private const int INTERNET_OPTION_REFRESH = 37;

        private const int INTERNET_PER_CONN_FLAGS = 1;
        private const int INTERNET_PER_CONN_PROXY_SERVER = 2;
        private const int INTERNET_PER_CONN_PROXY_BYPASS = 3;
        private const int INTERNET_PER_CONN_AUTOCONFIG_URL = 4;
        private const int PROXY_TYPE_DIRECT = 0x00000001;
        private const int PROXY_TYPE_PROXY = 0x00000002;
        private const int PROXY_TYPE_AUTO_PROXY_URL = 0x00000004;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private struct InternetPerConnOptionList
        {
            public int dwSize;
            public IntPtr szConnection;
            public int dwOptionCount;
            public int dwOptionError;
            public IntPtr options;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private struct InternetConnectionOption
        {
            public int m_Option;
            public InternetConnectionOptionValue m_Value;

            [StructLayout(LayoutKind.Explicit)]
            public struct InternetConnectionOptionValue
            {
                [FieldOffset(0)] public System.Runtime.InteropServices.ComTypes.FILETIME m_FileTime;
                [FieldOffset(0)] public int m_Int;
                [FieldOffset(0)] public IntPtr m_StringPtr;
            }
        }

        [DllImport("wininet.dll", SetLastError = true, CharSet = CharSet.Auto)]
        private static extern bool InternetSetOption(
            IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);

        [DllImport("rasapi32.dll", SetLastError = true, CharSet = CharSet.Auto)]
        private static extern uint RasEnumEntries(
            IntPtr reserved, IntPtr lpszPhonebook,
            [In, Out] RasEntryName[] lprasentryname,
            ref int lpcb, ref int lpcEntries);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private struct RasEntryName
        {
            public int dwSize;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 257)]
            public string szEntryName;
            public int dwFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 261)]
            public string szPhonebookPath;
        }

        public static string? GetSystemPacUrl() => null;

        /// <summary>Manual proxy: FLAGS=DIRECT|PROXY, PROXY_SERVER, optional BYPASS. LAN + RAS.</summary>
        public static bool SetManualProxy(string hostPort, string? bypass)
        {
            if (string.IsNullOrWhiteSpace(hostPort))
                return false;

            string server = hostPort.Trim();
            string? exceptions = string.IsNullOrWhiteSpace(bypass) ? null : bypass.Trim();
            // type 2 in v2rayN: named proxy
            bool ok = SetConnectionProxy(null, type: 2, server, exceptions);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, type: 2, server, exceptions);
            return ok;
        }

        /// <summary>PAC: FLAGS=DIRECT|AUTO_PROXY_URL, AUTOCONFIG_URL, optional BYPASS.</summary>
        public static bool SetPacUrl(string pacUrl, string? bypass)
        {
            if (string.IsNullOrWhiteSpace(pacUrl))
                return false;

            string url = pacUrl.Trim();
            string? exceptions = string.IsNullOrWhiteSpace(bypass) ? null : bypass.Trim();
            // type 4 in v2rayN: autoproxy script
            bool ok = SetConnectionProxy(null, type: 4, url, exceptions);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, type: 4, url, exceptions);
            return ok;
        }

        /// <summary>Clear: FLAGS=DIRECT only.</summary>
        public static bool ClearProxy()
        {
            bool ok = SetConnectionProxy(null, type: 1, null, null);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, type: 1, null, null);
            return ok;
        }

        public static void NotifySettingsChanged()
        {
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_SETTINGS_CHANGED, IntPtr.Zero, 0);
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_REFRESH, IntPtr.Zero, 0);
        }

        /// <summary>
        /// type 1 = no proxy, 2 = named proxy, 4 = PAC URL.
        /// Uses the WinINet per-connection option layout used by V2rayN.
        /// </summary>
        private static bool SetConnectionProxy(string? connectionName, int type, string? strProxy, string? exceptions)
        {
            int optionCount = (type is 2 or 4)
                ? (string.IsNullOrEmpty(exceptions) ? 2 : 3)
                : 1;

            int flags = PROXY_TYPE_DIRECT;
            int payloadOption = INTERNET_PER_CONN_FLAGS;
            if (type == 2)
            {
                flags = PROXY_TYPE_DIRECT | PROXY_TYPE_PROXY;
                payloadOption = INTERNET_PER_CONN_PROXY_SERVER;
            }
            else if (type == 4)
            {
                flags = PROXY_TYPE_DIRECT | PROXY_TYPE_AUTO_PROXY_URL;
                payloadOption = INTERNET_PER_CONN_AUTOCONFIG_URL;
            }

            var options = new InternetConnectionOption[optionCount];
            options[0].m_Option = INTERNET_PER_CONN_FLAGS;
            options[0].m_Value.m_Int = flags;

            IntPtr proxyPtr = IntPtr.Zero;
            IntPtr bypassPtr = IntPtr.Zero;
            IntPtr connPtr = IntPtr.Zero;
            IntPtr optionsPtr = IntPtr.Zero;
            IntPtr listPtr = IntPtr.Zero;

            try
            {
                if (optionCount > 1)
                {
                    proxyPtr = Marshal.StringToHGlobalAuto(strProxy ?? "");
                    options[1].m_Option = payloadOption;
                    options[1].m_Value.m_StringPtr = proxyPtr;
                    if (optionCount > 2)
                    {
                        bypassPtr = Marshal.StringToHGlobalAuto(exceptions ?? "");
                        options[2].m_Option = INTERNET_PER_CONN_PROXY_BYPASS;
                        options[2].m_Value.m_StringPtr = bypassPtr;
                    }
                }

                var list = new InternetPerConnOptionList
                {
                    dwSize = Marshal.SizeOf<InternetPerConnOptionList>(),
                    szConnection = connectionName != null
                        ? (connPtr = Marshal.StringToHGlobalAuto(connectionName))
                        : IntPtr.Zero,
                    dwOptionCount = options.Length,
                    dwOptionError = 0
                };

                int optSize = Marshal.SizeOf<InternetConnectionOption>();
                optionsPtr = Marshal.AllocCoTaskMem(optSize * options.Length);
                for (int i = 0; i < options.Length; i++)
                    Marshal.StructureToPtr(options[i], IntPtr.Add(optionsPtr, i * optSize), false);
                list.options = optionsPtr;

                listPtr = Marshal.AllocCoTaskMem(list.dwSize);
                Marshal.StructureToPtr(list, listPtr, false);

                bool ok = InternetSetOption(
                    IntPtr.Zero,
                    INTERNET_OPTION_PER_CONNECTION_OPTION,
                    listPtr,
                    list.dwSize);

                int error = ok ? 0 : Marshal.GetLastWin32Error();
                if (ok)
                {
                    InternetSetOption(IntPtr.Zero, INTERNET_OPTION_SETTINGS_CHANGED, IntPtr.Zero, 0);
                    InternetSetOption(IntPtr.Zero, INTERNET_OPTION_REFRESH, IntPtr.Zero, 0);
                }
                else
                {
                    System.Diagnostics.Debug.WriteLine(
                        $"InternetSetOption PER_CONNECTION failed: error={error}");
                }

                return ok;
            }
            finally
            {
                if (proxyPtr != IntPtr.Zero) Marshal.FreeHGlobal(proxyPtr);
                if (bypassPtr != IntPtr.Zero) Marshal.FreeHGlobal(bypassPtr);
                if (connPtr != IntPtr.Zero) Marshal.FreeHGlobal(connPtr);
                if (optionsPtr != IntPtr.Zero) Marshal.FreeCoTaskMem(optionsPtr);
                if (listPtr != IntPtr.Zero) Marshal.FreeCoTaskMem(listPtr);
            }
        }

        private static List<string> EnumerateRasEntries()
        {
            var names = new List<string>();
            try
            {
                int entries = 0;
                var buf = new RasEntryName[1];
                int bufferSize = Marshal.SizeOf<RasEntryName>();
                buf[0].dwSize = bufferSize;

                uint result = RasEnumEntries(IntPtr.Zero, IntPtr.Zero, buf, ref bufferSize, ref entries);
                const uint ERROR_BUFFER_TOO_SMALL = 603;
                if (result == ERROR_BUFFER_TOO_SMALL)
                {
                    int count = Math.Max(1, bufferSize / Marshal.SizeOf<RasEntryName>());
                    buf = new RasEntryName[count];
                    for (int i = 0; i < buf.Length; i++)
                        buf[i].dwSize = Marshal.SizeOf<RasEntryName>();
                    result = RasEnumEntries(IntPtr.Zero, IntPtr.Zero, buf, ref bufferSize, ref entries);
                }
                if (result == 0)
                {
                    for (int i = 0; i < entries && i < buf.Length; i++)
                    {
                        if (!string.IsNullOrEmpty(buf[i].szEntryName))
                            names.Add(buf[i].szEntryName);
                    }
                }
            }
            catch { /* no RAS is fine */ }
            return names;
        }
    }
}
