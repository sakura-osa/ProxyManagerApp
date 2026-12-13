using System;
using System.Collections.Generic;
using System.Windows.Forms;

namespace Shared.IPC
{
    public sealed class AppCommandRouter : IDisposable
    {
        private readonly List<AppCommandListener> _listeners = new();

        public AppCommandRouter(
            ApplicationContext context,
            Action? checkUpdate = null,
            Action? autoUpdate = null,
            Action? updateAvailable = null,
            Action? updateNotAvailable = null,
            Action? exit = null
        )
        {
            _listeners.Add(new AppCommandListener(
                AppCommand.Exit,
                context.ExitThread
            ));

            if (checkUpdate != null)
            {
                _listeners.Add(new AppCommandListener(
                    AppCommand.CheckUpdate,
                    checkUpdate
                ));
            }
            if(autoUpdate != null)
            {
                _listeners.Add(new AppCommandListener(
                    AppCommand.AutoUpdate,
                    autoUpdate
                ));                
            }

            if (updateAvailable != null)
            {
                _listeners.Add(new AppCommandListener(
                    AppCommand.UpdateAvailable,
                    updateAvailable
                ));
            }

            if (updateNotAvailable != null)
            {
                _listeners.Add(new AppCommandListener(
                    AppCommand.UpdateNotAvailable,
                    updateNotAvailable
                ));
            }
        }

        public void Dispose()
        {
            foreach (var l in _listeners)
                l.Dispose();
        }
    }
}
