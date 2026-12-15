using System;
using System.Threading;

namespace Shared.IPC
{
    public static class AppCommandSender
    {
        /// <summary>
        /// Sends a command to an already running instance.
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
                // No running instance was found.
                return false;
            }
        }
    }
}
