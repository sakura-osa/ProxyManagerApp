namespace Shared.IPC
{
    internal static class AppCommandNames
    {
        private const string Prefix = "Global\\ProxyManager";

        public static string Event(AppCommand command)
            => $"{Prefix}.{command}";
    }
}
