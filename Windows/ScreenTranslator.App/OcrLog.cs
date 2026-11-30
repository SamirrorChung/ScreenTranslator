namespace ScreenTranslator;

internal sealed record OcrLineRecord(string Text, double Confidence);

internal sealed record OcrExchange(DateTimeOffset At, IReadOnlyList<OcrLineRecord> Lines, string Engine);

internal static class OcrLog
{
    private static readonly object Gate = new();
    private static OcrExchange? _latest;

    public static event Action? Changed;

    public static OcrExchange? Latest
    {
        get
        {
            lock (Gate) return _latest;
        }
    }

    public static void Record(OcrExchange exchange)
    {
        lock (Gate) _latest = exchange;
        var handler = Changed;
        if (handler is null) return;
        try
        {
            handler();
        }
        catch (Exception)
        {
        }
    }
}
