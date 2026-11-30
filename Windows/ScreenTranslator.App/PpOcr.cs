using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using RapidOcrNet;
using SkiaSharp;

namespace ScreenTranslator;

internal static class PpOcr
{
    public const string MissingMessage = "找不到 PP-OCRv5 的偵測模型。請重新建置後再試。";

    private const string RecUrl =
        "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/ch_PP-OCRv5_rec_mobile.onnx";
    private const string DictUrl =
        "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/paddle/PP-OCRv5/rec/ch_PP-OCRv5_rec_mobile/ppocrv5_dict.txt";

    private static readonly HttpClient Http = new()
    {
        Timeout = TimeSpan.FromMinutes(2),
    };

    private static readonly RapidOcrOptions Options = RapidOcrOptions.Default with
    {
        TextScore = 0f,
    };

    private static readonly object Gate = new();
    private static RapidOcr? _engine;

    static PpOcr()
    {
        Http.DefaultRequestHeaders.UserAgent.ParseAdd("ScreenTranslator");
    }

    public static bool BundledModelsPresent()
    {
        var folder = BundledFolder();
        return File.Exists(Path.Combine(folder, "ch_PP-OCRv5_mobile_det.onnx"))
            && File.Exists(Path.Combine(folder, "ch_PP-LCNet_x0_25_textline_ori_cls_mobile.onnx"));
    }

    public static IReadOnlyList<RecognizedLine> Recognize(byte[] bgra, int width, int height)
    {
        if (width <= 1 || height <= 1 || bgra.Length < width * height * 4)
            throw new CaptureException("沒有截到畫面");

        lock (Gate)
        {
            EnsureReady();
            using var bitmap = ToBitmap(bgra, width, height);
            var result = _engine!.Detect(bitmap, Options);
            var lines = new List<RecognizedLine>();
            var logged = new List<OcrLineRecord>();
            if (result?.TextBlocks is not null)
            {
                foreach (var block in result.TextBlocks)
                {
                    var text = block.Text?.Trim();
                    if (string.IsNullOrWhiteSpace(text)) continue;
                    var confidence = Average(block.CharScores);
                    logged.Add(new OcrLineRecord(text, confidence));
                    if (block.BoxPoints is null || block.BoxPoints.Length < 4) continue;
                    var minX = Math.Clamp(Min(block.BoxPoints, point => point.X), 0, width);
                    var minY = Math.Clamp(Min(block.BoxPoints, point => point.Y), 0, height);
                    var maxX = Math.Clamp(Max(block.BoxPoints, point => point.X), 0, width);
                    var maxY = Math.Clamp(Max(block.BoxPoints, point => point.Y), 0, height);
                    if (maxX - minX < 1 || maxY - minY < 1) continue;
                    lines.Add(new RecognizedLine(text, minX, minY, maxX - minX, maxY - minY, confidence));
                }
            }

            OcrLog.Record(new OcrExchange(DateTimeOffset.Now, logged));
            return lines;
        }
    }

    private static void EnsureReady()
    {
        if (_engine is not null) return;
        if (!BundledModelsPresent()) throw new CaptureException(MissingMessage);

        var cache = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "ScreenTranslator",
            "ppocrv5");
        Directory.CreateDirectory(cache);
        var rec = Path.Combine(cache, "ch_PP-OCRv5_rec_mobile.onnx");
        var dict = Path.Combine(cache, "ppocrv5_dict.txt");
        DownloadIfMissing(rec, RecUrl);
        DownloadIfMissing(dict, DictUrl);

        var folder = BundledFolder();
        var engine = new RapidOcr();
        engine.InitModels(
            Path.Combine(folder, "ch_PP-OCRv5_mobile_det.onnx"),
            Path.Combine(folder, "ch_PP-LCNet_x0_25_textline_ori_cls_mobile.onnx"),
            rec,
            dict);
        _engine = engine;
    }

    private static void DownloadIfMissing(string path, string url)
    {
        var info = new FileInfo(path);
        if (info.Exists && info.Length > 0) return;
        try
        {
            using var response = Http.GetAsync(url).GetAwaiter().GetResult();
            response.EnsureSuccessStatusCode();
            using var stream = response.Content.ReadAsStream();
            using var file = File.Create(path);
            stream.CopyTo(file);
        }
        catch (Exception)
        {
            if (File.Exists(path) && new FileInfo(path).Length == 0)
                File.Delete(path);
            throw new CaptureException("無法下載 PP-OCRv5 日文辨識模型。請確認可以連線後再試。");
        }
    }

    private static string BundledFolder() =>
        Path.Combine(AppContext.BaseDirectory, "models", "v5");

    private static SKBitmap ToBitmap(byte[] bgra, int width, int height)
    {
        var bitmap = new SKBitmap(new SKImageInfo(width, height, SKColorType.Bgra8888, SKAlphaType.Premul));
        var packed = width * 4;
        var pixels = bitmap.GetPixels();
        if (bitmap.RowBytes == packed)
        {
            Marshal.Copy(bgra, 0, pixels, packed * height);
            return bitmap;
        }

        for (var y = 0; y < height; y++)
            Marshal.Copy(bgra, y * packed, pixels + y * bitmap.RowBytes, packed);
        return bitmap;
    }

    private static double Average(IReadOnlyList<float>? scores)
    {
        if (scores is null || scores.Count == 0) return 1;
        double sum = 0;
        var counted = 0;
        foreach (var score in scores)
        {
            if (score <= 0 || score > 1) continue;
            sum += score;
            counted++;
        }
        return counted == 0 ? 1 : sum / counted;
    }

    private static float Min(SKPointI[] points, Func<SKPointI, int> pick)
    {
        var value = pick(points[0]);
        for (var i = 1; i < points.Length; i++)
            value = Math.Min(value, pick(points[i]));
        return value;
    }

    private static float Max(SKPointI[] points, Func<SKPointI, int> pick)
    {
        var value = pick(points[0]);
        for (var i = 1; i < points.Length; i++)
            value = Math.Max(value, pick(points[i]));
        return value;
    }
}
