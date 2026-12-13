// namespace Shared.Update;

namespace Shared.Update
{
    public sealed class UpdateProgress
    {
        public UpdateStage Stage { get; init; }
        public int Percent { get; init; }
        public string Message { get; init; } = string.Empty;
    }
}
