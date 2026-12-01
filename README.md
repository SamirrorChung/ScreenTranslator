# 螢幕翻譯

在畫面上圈一塊區域，程式定期擷取（Mac 約每 250 毫秒，Windows 約每 150 毫秒）。文字沒變就略過；有變就用本機 [Ollama](https://ollama.com) 譯成繁體中文，再把譯文蓋回原處。遮罩可以點穿，也不會被自己擷取進去。

同一套行為有兩個獨立程式，沒有共用程式碼：

| | Mac | Windows |
| --- | --- | --- |
| 程式 | Swift 6、AppKit 選單列 | C#、WPF，系統匣 |
| 系統 | macOS 14 以上 | Windows 10 2004 以上，含 Windows 11 |
| 擷取 | ScreenCaptureKit | 螢幕 BitBlt |
| 辨識 | Apple Vision | PP-OCRv5，可改回剪取工具 OneOCR |
| 設定 | UserDefaults | `%AppData%\ScreenTranslator\settings.json` |

預設連到 `http://127.0.0.1:11434`，模型是 `qwen2.5:7b`。目標語言固定是繁體中文。

## 使用

先讓 Ollama 在本機跑起來，並拉下模型：

```bash
ollama pull qwen2.5:7b
```

然後：

1. 開啟程式。Mac 圖示在選單列；Windows 圖示在系統匣，左鍵打開選單。
2. 選「圈選區域」，在同一個螢幕上拖出範圍。按 Esc 取消。範圍太小（不到約 24 點）不會採用。
3. 選「開始」。選單會改成「暫停」。
4. 「設定…」可改來源語言、模型名稱、Ollama 位址和遮罩不透明度。

程式執行時可以用全域快速鍵，遊戲或影片在前面也有效：Shift+A 圈選區域、Shift+S 開始或暫停、Shift+D 打開紀錄、Shift+R 重新整理。這段時間其他程式收不到這四組按鍵。

來源語言有：自動、日文、英文、簡體中文、繁體中文。

- Mac 的「自動」會依序嘗試日文、英文、繁體中文、簡體中文，並依辨識信心取用。
- Windows 預設用 PP-OCRv5，設定裡可以改回剪取工具 OneOCR。來源語言只影響翻譯提示。背景一直在動也會辨識。

兩邊都要連續兩次讀到同一段文字才翻譯，避免逐字跳出或辨識抖動時閃爍。小寫假名母音（例如「はぁ」和「はあ」）視為同一句，不會重翻；「きゃ」「って」這類會改變意思的字維持原樣。連續兩次沒有讀到文字就清掉遮罩。Shift+R 會立刻再辨識一次，就算畫面沒有變。「紀錄」顯示最近一次辨識，以及送去 Ollama 的提示、原文和回應。

翻譯結果會快取。

### Mac 權限

第一次擷取要允許螢幕錄製。若系統沒有跳出詢問，到「系統設定 › 隱私權與安全性 › 螢幕錄製」打開這個 App，然後重新開啟。

### Windows 光學字元辨識

Windows 版預設使用 PP-OCRv5 的中日文模型。畫面一直在動時，它大約每秒才辨識一次，避免顯示卡持續滿載。剪取工具仍大約每 150 毫秒看一次。偵測模型會跟著建置結果放在程式旁邊的 `models\v5`。第一次辨識時，識別模型會下載到 `%LocalAppData%\ScreenTranslator\ppocrv5`，需要網路。設定裡的「辨識」可以改回剪取工具 OneOCR；選這項時要已安裝「剪取工具」，第一次辨識會把辨識檔複製到 `%LocalAppData%\ScreenTranslator\oneocr`。設定視窗的「重新整理」會立刻再辨識一次，就算畫面沒有變。

## 建置

Mac 需要 Swift 6 工具鏈。在存放庫根目錄執行：

```bash
swift test --package-path Mac
scripts/build-app.sh
```

產出是 `dist/ScreenTranslator.app`。

Windows 11 可以一次裝好並建置。在存放庫根目錄執行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup-windows.ps1
```

它會檢查並補上 .NET 8 SDK 與 Ollama，拉下預設模型 `qwen2.5:7b`，然後建置並啟動。要換模型：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup-windows.ps1 -Model qwen3.5:9b
```

需要網路。安裝程式可能跳出系統許可。識別模型不會從別台電腦拷來；第一次辨識時下載到 `%LocalAppData%\ScreenTranslator\ppocrv5`。

若這些都已經裝好，只要自己建置。需要 .NET 8 SDK（`Windows/global.json` 指定 8.0.406，可往後相容到同系列較新的 8.x）：

```powershell
dotnet test Windows\ScreenTranslator.sln
scripts\build-windows.ps1
```

產出在 `dist\windows\`。這是依賴本機執行環境的發佈，目標機器要安裝 **.NET 8 Desktop Runtime**。請帶走整個資料夾：`ScreenTranslator.exe` 還需要旁邊的 dll 和 json。兩個 `.pdb` 只是除錯符號，可以不拷。

`dist/`、`.build/`、`bin/`、`obj/` 都已忽略，不會進 git。

## 目錄

```
Mac/
  App/                         介面、擷取、遮罩
  Core/                        翻譯流程與 Ollama 用戶端
  Tests/TranslatorCoreTests/   流程測試
  Support/Info.plist
  Package.swift
scripts/build-app.sh
scripts/build-windows.ps1
scripts/setup-windows.ps1
Windows/
  ScreenTranslator.Core/         同一套翻譯流程的 C# 實作
  ScreenTranslator.Core.Tests/
  ScreenTranslator.App/          系統匣、設定、擷取與遮罩
```

## 限制

- 沒有安裝程式。Mac 和 Windows 的全域快速鍵都是 Shift+A、Shift+S、Shift+D、Shift+R。
- 獨佔全螢幕的遊戲在 Windows 上可能擷到黑畫面。視窗化或無邊框的影片與字幕可以擷。
- 遮罩是點擊穿透的，所以設定視窗不要設成永遠在最上層，否則會被遮罩擋住卻點不到。
