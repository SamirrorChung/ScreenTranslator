namespace ScreenTranslator;

internal enum OcrEngine
{
    PpOcrV5,
    OneOcr,
}

internal static class OcrEngines
{
    public static OcrEngine Parse(string? value) =>
        string.Equals(value, "oneocr", StringComparison.OrdinalIgnoreCase)
            ? OcrEngine.OneOcr
            : OcrEngine.PpOcrV5;

    public static string Raw(OcrEngine engine) =>
        engine == OcrEngine.OneOcr ? "oneocr" : "ppocrv5";

    public static string Label(OcrEngine engine) =>
        engine == OcrEngine.OneOcr ? "剪取工具" : "PP-OCRv5";
}

internal static class TextRecognizer
{
    public static string MissingPackMessage(OcrEngine engine) =>
        engine == OcrEngine.OneOcr ? OneOcr.MissingMessage : PpOcr.MissingMessage;

    public static bool IsAvailable(OcrEngine engine)
    {
        try
        {
            return engine == OcrEngine.OneOcr ? OneOcr.IsInstalled() : PpOcr.BundledModelsPresent();
        }
        catch (Exception)
        {
            return false;
        }
    }

    public static Task<IReadOnlyList<RecognizedLine>> RecognizeAsync(
        byte[] bgra,
        int width,
        int height,
        OcrEngine engine)
    {
        return Task.Run(() =>
        {
            var lines = engine == OcrEngine.OneOcr
                ? OneOcr.Recognize(bgra, width, height)
                : PpOcr.Recognize(bgra, width, height);
            OcrLog.Record(new OcrExchange(
                DateTimeOffset.Now,
                lines.Select(line => new OcrLineRecord(line.Text, line.Confidence)).ToList(),
                OcrEngines.Label(engine)));
            return lines;
        });
    }
}
