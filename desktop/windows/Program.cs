using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace PhotoSizeTool;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new MainWindow(args.Contains("--smoke-test")));
    }
}

internal sealed class MainWindow : Form
{
    private const string Page = "https://app.photosizetool.invalid/index.html";
    private readonly WebView2 web = new() { Dock = DockStyle.Fill };
    private readonly bool smoke;
    private readonly System.Windows.Forms.Timer timeout = new() { Interval = 20000 };

    public MainWindow(bool smoke)
    {
        this.smoke = smoke;
        Text = "轻便";
        Width = 1000;
        Height = 760;
        StartPosition = FormStartPosition.CenterScreen;
        Controls.Add(web);
        Shown += async (_, _) => await StartAsync();
        timeout.Tick += (_, _) => Environment.Exit(1);
        if (smoke) timeout.Start();
    }

    private async Task StartAsync()
    {
        try
        {
            await web.EnsureCoreWebView2Async();
            var core = web.CoreWebView2;
            core.SetVirtualHostNameToFolderMapping("app.photosizetool.invalid", Path.Combine(AppContext.BaseDirectory, "wwwroot"), CoreWebView2HostResourceAccessKind.Deny);
            core.Settings.AreDevToolsEnabled = false;
            core.NavigationStarting += (_, e) => { if (e.Uri != Page) e.Cancel = true; };
            core.NewWindowRequested += (_, e) => e.Handled = true;
            core.AddWebResourceRequestedFilter("http://*", CoreWebView2WebResourceContext.All);
            core.AddWebResourceRequestedFilter("https://*", CoreWebView2WebResourceContext.All);
            core.WebResourceRequested += (_, e) =>
            {
                if (string.Equals(e.Request.Uri, Page, StringComparison.Ordinal)) return;
                e.Response = core.Environment.CreateWebResourceResponse(null, 403, "Forbidden", "");
            };
            core.DownloadStarting += (_, e) =>
            {
                if (!e.DownloadOperation.Uri.StartsWith("blob:", StringComparison.OrdinalIgnoreCase)) { e.Cancel = true; return; }
                e.Handled = true;
                var deferral = e.GetDeferral();
                try
                {
                    BeginInvoke((Action)(() =>
                    {
                        try
                        {
                            using var dialog = new SaveFileDialog { FileName = Path.GetFileName(e.ResultFilePath), Filter = "JPEG 图片 (*.jpg)|*.jpg|所有文件 (*.*)|*.*" };
                            if (dialog.ShowDialog(this) == DialogResult.OK) e.ResultFilePath = dialog.FileName;
                            else e.Cancel = true;
                        }
                        catch { e.Cancel = true; }
                        finally { deferral.Complete(); }
                    }));
                }
                catch
                {
                    e.Cancel = true;
                    deferral.Complete();
                }
            };
            core.NavigationCompleted += async (_, e) =>
            {
                if (!smoke) return;
                if (!e.IsSuccess) { Environment.Exit(1); return; }
                try
                {
                    if (Text != "轻便") { Environment.Exit(1); return; }
                    await core.ExecuteScriptAsync("""
                        (() => {
                          window.__desktopSmokeResult = 'pending';
                          (async () => {
                            if (document.readyState !== 'complete' || document.title !== '轻便' ||
                                !document.getElementById('file') || !document.getElementById('compress') ||
                                typeof compressPhoto !== 'function') throw new Error('Page initialization failed');
                            const source = document.createElement('canvas');
                            source.width = 16; source.height = 12;
                            const context = source.getContext('2d');
                            if (!context) throw new Error('Canvas unavailable');
                            context.fillStyle = '#2388bb'; context.fillRect(0, 0, 16, 12);
                            const sourceBlob = await new Promise(resolve => source.toBlob(resolve, 'image/png'));
                            if (!sourceBlob) throw new Error('Source image encoding failed');
                            const sourceUrl = URL.createObjectURL(sourceBlob);
                            let result;
                            const minBytes = 1, maxBytes = 100000;
                            try {
                              const image = new Image();
                              image.src = sourceUrl;
                              await image.decode();
                              result = await compressPhoto(image, { minBytes, maxBytes, width: 8, height: 6, allowResize: false });
                            } finally {
                              URL.revokeObjectURL(sourceUrl);
                            }
                            const bytes = new Uint8Array(await result.blob.arrayBuffer());
                            const decoded = await createImageBitmap(result.blob);
                            const valid = result.blob.type.toLowerCase() === 'image/jpeg' &&
                              result.blob.size >= minBytes && result.blob.size <= maxBytes &&
                              bytes.length === result.blob.size && bytes[0] === 0xff && bytes[1] === 0xd8 &&
                              bytes[bytes.length - 2] === 0xff && bytes[bytes.length - 1] === 0xd9 &&
                              result.width === 8 && result.height === 6 && decoded.width === 8 && decoded.height === 6;
                            decoded.close();
                            window.__desktopSmokeResult = valid ? 'pass' : 'fail';
                          })().catch(() => { window.__desktopSmokeResult = 'fail'; });
                        })();
                        """);
                    while (true)
                    {
                        await Task.Delay(100);
                        var result = await core.ExecuteScriptAsync("window.__desktopSmokeResult");
                        if (result == "\"pass\"") { Environment.Exit(0); return; }
                        if (result != "\"pending\"") { Environment.Exit(1); return; }
                    }
                }
                catch { Environment.Exit(1); }
            };
            core.Navigate(Page);
        }
        catch (Exception ex)
        {
            if (smoke) Environment.Exit(1);
            MessageBox.Show(this, "无法启动 WebView2。请确认已安装 Microsoft Edge WebView2 Runtime。\n" + ex.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
        }
    }
}
