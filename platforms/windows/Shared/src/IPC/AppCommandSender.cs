using System;
using System.Threading;

namespace Shared.IPC
{
    public static class AppCommandSender
    {
        /// <summary>
        /// 向已运行实例发送命令
        /// </summary>
        public static bool Send(AppCommand command)
        {
            try
            {
                using var ev = EventWaitHandle.OpenExisting(
                    AppCommandNames.Event(command)
                );
                ev.Set();
                return true;
            }
            catch
            {
                // 没有运行实例
                return false;
            }
        }
    }
}
