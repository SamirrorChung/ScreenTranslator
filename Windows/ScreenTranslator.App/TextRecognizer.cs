namespace ScreenTranslator;

internal static class TextRecognizer
{
    public static string MissingPackMessage(SourceLanguage language) => PpOcr.MissingMessage;

    public static bool IsAvailable(SourceLanguage language)
    {
        _ = language;
        try
        {
            return PpOcr.BundledModelsPresent();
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
        SourceLanguage language)
    {
        _ = language;
        return Task.Run(() => PpOcr.Recognize(bgra, width, height));
    }
}
