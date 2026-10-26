using ArcX.Core.Import;
using ArcX.Core.Models;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.Storage.Pickers;

namespace ArcX.Views;

/// <summary>Imports Arc for Windows' sidebar. Arc is an MSIX app, so its data lives under
/// %LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_*\LocalCache\Local\Arc. Cookies and passwords stay
/// in Arc: Chromium on Windows encrypts them with a DPAPI-protected key (and app-bound encryption in
/// recent versions), and ArcX does not try to decrypt them.</summary>
public sealed partial class ArcImportDialog : ContentDialog
{
    private readonly BrowserViewModel _browser;
    private readonly Window _owner;
    private string? _sidebarPath;

    public ArcImportDialog(BrowserViewModel browser, Window owner)
    {
        _browser = browser;
        _owner = owner;
        InitializeComponent();
        var folder = ArcLocator.FindArcFolder(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData));
        SetPath(folder is null ? null : Path.Combine(folder, ArcLocator.SidebarFileName));
    }

    private void SetPath(string? path)
    {
        _sidebarPath = path;
        PathText.Text = path ?? "Arc's StorableSidebar.json wasn't found automatically. Choose it, or copy it from " +
                                @"%LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_…\LocalCache\Local\Arc.";
        IsPrimaryButtonEnabled = path is not null;
    }

    private async void OnChoose(object sender, RoutedEventArgs e)
    {
        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.ComputerFolder };
        picker.FileTypeFilter.Add(".json");
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(_owner));
        var file = await picker.PickSingleFileAsync();
        if (file is not null) SetPath(file.Path);
    }

    private async void OnImport(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        args.Cancel = true; // keep the dialog open to show the report
        if (_sidebarPath is null) return;
        var deferral = args.GetDeferral();
        try
        {
            var json = await File.ReadAllTextAsync(_sidebarPath);
            var parsed = ArcSidebarParser.Parse(json);
            var bookmarks = new List<Bookmark>();
            var errors = new List<string>();
            if (BookmarksCheck.IsChecked == true && Path.GetDirectoryName(_sidebarPath) is { } folder)
            {
                foreach (var (profile, file) in ArcLocator.BookmarkFiles(folder))
                {
                    try { bookmarks.AddRange(ChromiumBookmarksParser.Parse(await File.ReadAllTextAsync(file))); }
                    catch (Exception ex) { errors.Add($"Bookmarks ({profile}): {ex.Message}"); }
                }
            }
            var report = _browser.ImportArc(parsed, bookmarks);
            ReportText.Text = report + (errors.Count > 0 ? Environment.NewLine + string.Join(Environment.NewLine, errors) : "");
            IsPrimaryButtonEnabled = false;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArcImportException)
        {
            ReportText.Text = "Import failed: " + ex.Message;
        }
        finally
        {
            deferral.Complete();
        }
    }
}
