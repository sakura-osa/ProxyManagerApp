using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace Shared.Utils
{
    /// <summary>
    /// System proxy via WinINet, marshaling aligned with the known-working v2rayN path
    /// (Sequential option list + nested Explicit value union, CoTaskMem, LAN + RAS).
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
        private const int INTERNET_PER_CONN_FLAGS_UI = 10;

        private const int PROXY_TYPE_DIRECT = 0x1;
        private const int PROXY_TYPE_PROXY = 0x2;
        private const int PROXY_TYPE_AUTO_PROXY_URL = 0x4;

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

        public static bool SetManualProxy(string hostPort, string? bypass)
        {
            if (string.IsNullOrWhiteSpace(hostPort))
                return false;

            string server = hostPort.Trim();
            string bypassList = string.IsNullOrWhiteSpace(bypass) ? "<local>" : bypass.Trim();
            int flags = PROXY_TYPE_DIRECT | PROXY_TYPE_PROXY;

            bool ok = SetConnectionProxy(null, flags, server, bypassList, clearPac: true);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, flags, server, bypassList, clearPac: true);

            NotifySettingsChanged();
            return ok;
        }

        public static bool SetPacUrl(string pacUrl, string? bypass)
        {
            if (string.IsNullOrWhiteSpace(pacUrl))
                return false;

            string bypassList = string.IsNullOrWhiteSpace(bypass) ? "<local>" : bypass.Trim();
            int flags = PROXY_TYPE_DIRECT | PROXY_TYPE_AUTO_PROXY_URL;

            bool ok = SetConnectionProxy(null, flags, pacUrl.Trim(), bypassList, clearPac: false, isPac: true);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, flags, pacUrl.Trim(), bypassList, clearPac: false, isPac: true);

            NotifySettingsChanged();
            return ok;
        }

        public static bool ClearProxy()
        {
            int flags = PROXY_TYPE_DIRECT;
            bool ok = SetConnectionProxy(null, flags, null, null, clearPac: true);
            foreach (var name in EnumerateRasEntries())
                ok |= SetConnectionProxy(name, flags, null, null, clearPac: true);

            NotifySettingsChanged();
            return ok;
        }

        public static void NotifySettingsChanged()
        {
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_SETTINGS_CHANGED, IntPtr.Zero, 0);
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_REFRESH, IntPtr.Zero, 0);
        }

        /// <summary>
        /// v2rayN-style apply for one connection (null = LAN).
        /// </summary>
        private static bool SetConnectionProxy(
            string? connectionName,
            int flags,
            string? proxyOrPac,
            string? exceptions,
            bool clearPac,
            bool isPac = false)
        {
            // Build options: FLAGS, FLAGS_UI, then server/pac, then bypass if any
            var optionList = new List<InternetConnectionOption>();

            optionList.Add(new InternetConnectionOption
            {
                m_Option = INTERNET_PER_CONN_FLAGS,
                m_Value = new InternetConnectionOption.InternetConnectionOptionValue { m_Int = flags }
            });
            optionList.Add(new InternetConnectionOption
            {
                m_Option = INTERNET_PER_CONN_FLAGS_UI,
                m_Value = new InternetConnectionOption.InternetConnectionOptionValue { m_Int = flags }
            });

            IntPtr str1 = IntPtr.Zero;
            IntPtr str2 = IntPtr.Zero;
            IntPtr str3 = IntPtr.Zero;

            try
            {
                if (!string.IsNullOrEmpty(proxyOrPac))
                {
                    int opt = isPac ? INTERNET_PER_CONN_AUTOCONFIG_URL : INTERNET_PER_CONN_PROXY_SERVER;
                    str1 = Marshal.StringToHGlobalAuto(proxyOrPac);
                    optionList.Add(new InternetConnectionOption
                    {
                        m_Option = opt,
                        m_Value = new InternetConnectionOption.InternetConnectionOptionValue { m_StringPtr = str1 }
                    });
                }

                if (clearPac && !isPac)
                {
                    str3 = Marshal.StringToHGlobalAuto("");
                    optionList.Add(new InternetConnectionOption
                    {
                        m_Option = INTERNET_PER_CONN_AUTOCONFIG_URL,
                        m_Value = new InternetConnectionOption.InternetConnectionOptionValue { m_StringPtr = str3 }
                    });
                }

                if (!string.IsNullOrEmpty(exceptions))
                {
                    str2 = Marshal.StringToHGlobalAuto(exceptions);
                    optionList.Add(new InternetConnectionOption
                    {
                        m_Option = INTERNET_PER_CONN_PROXY_BYPASS,
                        m_Value = new InternetConnectionOption.InternetConnectionOptionValue { m_StringPtr = str2 }
                    });
                }

                var options = optionList.ToArray();
                var list = new InternetPerConnOptionList();
                list.dwSize = Marshal.SizeOf<InternetPerConnOptionList>();
                list.szConnection = connectionName != null
                    ? Marshal.StringToHGlobalAuto(connectionName)
                    : IntPtr.Zero;
                list.dwOptionCount = options.Length;
                list.dwOptionError = 0;

                int optSize = Marshal.SizeOf<InternetConnectionOption>();
                IntPtr optionsPtr = Marshal.AllocCoTaskMem(optSize * options.Length);
                for (int i = 0; i < options.Length; i++)
                {
                    IntPtr dest = IntPtr.Add(optionsPtr, i * optSize);
                    Marshal.StructureToPtr(options[i], dest, false);
                }
                list.options = optionsPtr;

                IntPtr listPtr = Marshal.AllocCoTaskMem(list.dwSize);
                Marshal.StructureToPtr(list, listPtr, false);

                bool ok = InternetSetOption(
                    IntPtr.Zero,
                    INTERNET_OPTION_PER_CONNECTION_OPTION,
                    listPtr,
                    list.dwSize);

                int err = ok ? 0 : Marshal.GetLastWin32Error();

                if (list.szConnection != IntPtr.Zero)
                    Marshal.FreeHGlobal(list.szConnection);
                Marshal.FreeCoTaskMem(optionsPtr);
                Marshal.FreeCoTaskMem(listPtr);

                if (!ok)
                    System.Diagnostics.Debug.WriteLine($"InternetSetOption PER_CONNECTION failed: {err}");

                return ok;
            }
            finally
            {
                if (str1 != IntPtr.Zero) Marshal.FreeHGlobal(str1);
                if (str2 != IntPtr.Zero) Marshal.FreeHGlobal(str2);
                if (str3 != IntPtr.Zero) Marshal.FreeHGlobal(str3);
            }
        }

        private static List<string> EnumerateRasEntries()
        {
            var names = new List<string>();
            try
            {
                int entries = 0;
                var rasEntryNames = new RasEntryName[1];
                int bufferSize = Marshal.SizeOf<RasEntryName>();
                rasEntryNames[0].dwSize = bufferSize;

                uint result = RasEnumEntries(IntPtr.Zero, IntPtr.Zero, rasEntryNames, ref bufferSize, ref entries);
                const uint ERROR_BUFFER_TOO_SMALL = 603;
                if (result == ERROR_BUFFER_TOO_SMALL)
                {
                    int count = Math.Max(1, bufferSize / Marshal.SizeOf<RasEntryName>());
                    rasEntryNames = new RasEntryName[count];
                    for (int i = 0; i < rasEntryNames.Length; i++)
                        rasEntryNames[i].dwSize = Marshal.SizeOf<RasEntryName>();
                    result = RasEnumEntries(IntPtr.Zero, IntPtr.Zero, rasEntryNames, ref bufferSize, ref entries);
                }
                if (result == 0)
                {
                    for (int i = 0; i < entries && i < rasEntryNames.Length; i++)
                    {
                        if (!string.IsNullOrEmpty(rasEntryNames[i].szEntryName))
                            names.Add(rasEntryNames[i].szEntryName);
                    }
                }
            }
            catch
            {
                // no RAS entries is fine
            }
            return names;
        }
    }
}
