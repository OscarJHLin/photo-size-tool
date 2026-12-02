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
        Text = "照片压缩";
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
                    var result = await core.ExecuteScriptAsync("document.readyState === 'complete' && !!document.getElementById('file') && !!document.getElementById('compress') && typeof compressPhoto === 'function'");
                    Environment.Exit(result == "true" ? 0 : 1);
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
