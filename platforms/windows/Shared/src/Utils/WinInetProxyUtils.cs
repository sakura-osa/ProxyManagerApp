using System;
using System.Runtime.InteropServices;

namespace Shared.Utils
{
    public static class WinInetProxyUtils
    {
        private const int INTERNET_OPTION_PER_CONNECTION_OPTION = 75;
        private const int INTERNET_PER_CONN_AUTOCONFIG_URL = 4;

        [StructLayout(LayoutKind.Sequential)]
        private struct INTERNET_PER_CONN_OPTION_LIST
        {
            public int dwSize;
            public IntPtr pszConnection;
            public int dwOptionCount;
            public int dwOptionError;
            public IntPtr pOptions;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct INTERNET_PER_CONN_OPTION
        {
            public int dwOption;
            public INTERNET_PER_CONN_OPTION_VALUE Value;
        }

        [StructLayout(LayoutKind.Explicit)]
        private struct INTERNET_PER_CONN_OPTION_VALUE
        {
            [FieldOffset(0)] public IntPtr pszValue;
        }

        [DllImport("wininet.dll", SetLastError = true)]
        private static extern bool InternetQueryOption(
            IntPtr hInternet,
            int dwOption,
            IntPtr lpBuffer,
            ref int lpdwBufferLength
        );

        /// <summary>
        /// Gets the system-configured PAC URL, whether or not it is enabled.
        /// </summary>
        public static string? GetSystemPacUrl()
        {
            var option = new INTERNET_PER_CONN_OPTION { dwOption = INTERNET_PER_CONN_AUTOCONFIG_URL };
            int optionSize = Marshal.SizeOf(option);
            IntPtr optionPtr = Marshal.AllocHGlobal(optionSize);

            try
            {
                Marshal.StructureToPtr(option, optionPtr, false);

                var optionList = new INTERNET_PER_CONN_OPTION_LIST
                {
                    dwSize = Marshal.SizeOf<INTERNET_PER_CONN_OPTION_LIST>(),
                    pszConnection = IntPtr.Zero, // Default LAN connection.
                    dwOptionCount = 1,
                    dwOptionError = 0,
                    pOptions = optionPtr
                };

                int listSize = Marshal.SizeOf(optionList);
                IntPtr listPtr = Marshal.AllocHGlobal(listSize);

                try
                {
                    Marshal.StructureToPtr(optionList, listPtr, false);

                    if (!InternetQueryOption(IntPtr.Zero, INTERNET_OPTION_PER_CONNECTION_OPTION, listPtr, ref listSize))
                        return null;

                    var resultOption = Marshal.PtrToStructure<INTERNET_PER_CONN_OPTION>(optionPtr);

                    if (resultOption.Value.pszValue != IntPtr.Zero)
                        return Marshal.PtrToStringAnsi(resultOption.Value.pszValue);

                    return null;
                }
                finally
                {
                    Marshal.FreeHGlobal(listPtr);
                }
            }
            finally
            {
                Marshal.FreeHGlobal(optionPtr);
            }
        }
    }
}
