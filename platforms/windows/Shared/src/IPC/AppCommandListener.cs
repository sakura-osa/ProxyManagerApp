using System;
using System.Threading;

namespace Shared.IPC
{
    public sealed class AppCommandListener : IDisposable
    {
        private readonly EventWaitHandle _event;
        private readonly Thread _thread;
        private readonly Action _handler;
        private bool _disposed;

        public AppCommandListener(AppCommand command, Action handler)
        {
            _handler = handler;

            _event = new EventWaitHandle(
                false,
                EventResetMode.AutoReset,
                AppCommandNames.Event(command)
            );

            _thread = new Thread(Listen)
            {
                IsBackground = true,
                Name = $"IPC-{command}"
            };
            _thread.Start();
        }

        private void Listen()
        {
            while (!_disposed)
            {
                _event.WaitOne();
                if (_disposed) break;

                try
                {
                    _handler();
                }
                catch
                {
                    // Prevent IPC thread exceptions from crashing the application.
                }
            }
        }

        public void Dispose()
        {
            _disposed = true;
            _event.Set(); // Wake the thread.
            _event.Dispose();
        }
    }
}
