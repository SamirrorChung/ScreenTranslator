using System.Runtime.InteropServices;
using System.Windows.Interop;

namespace ScreenTranslator;

internal sealed class HotkeyController : IDisposable
{
    private const int WmHotkey = 0x0312;
    private const uint ModShift = 0x0004;
    private const uint ModNoRepeat = 0x4000;

    private readonly AppModel _model;
    private readonly HwndSource _source;
    private readonly List<int> _ids = new();

    public HotkeyController(AppModel model)
    {
        _model = model;
        _source = new HwndSource(new HwndSourceParameters("ScreenTranslatorHotkeys")
        {
            ParentWindow = new IntPtr(-3),
            WindowStyle = 0,
        });
        _source.AddHook(OnMessage);

        var failed = new List<string>();
        TryRegister(1, 0x41, "Shift+A", failed);
        TryRegister(2, 0x53, "Shift+S", failed);
        TryRegister(3, 0x44, "Shift+D", failed);
        TryRegister(4, 0x52, "Shift+R", failed);
        if (failed.Count > 0)
            _model.NoteHotkeyFailure(string.Join("、", failed));
    }

    public void Dispose()
    {
        foreach (var id in _ids)
            UnregisterHotKey(_source.Handle, id);
        _ids.Clear();
        _source.RemoveHook(OnMessage);
        _source.Dispose();
    }

    private void TryRegister(int id, uint key, string label, List<string> failed)
    {
        if (!RegisterHotKey(_source.Handle, id, ModShift | ModNoRepeat, key))
        {
            failed.Add(label);
            return;
        }
        _ids.Add(id);
    }

    private IntPtr OnMessage(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg != WmHotkey) return IntPtr.Zero;
        switch (wParam.ToInt32())
        {
            case 1:
                _model.SelectRegion();
                break;
            case 2:
                _model.ToggleRunning();
                break;
            case 3:
                LogWindow.ShowLatest();
                break;
            case 4:
                _model.Refresh();
                break;
            default:
                return IntPtr.Zero;
        }
        handled = true;
        return IntPtr.Zero;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
