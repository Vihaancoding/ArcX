using ArcX.Core.Services;
using ArcX.ViewModels;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace ArcX;

public partial class App : Application
{
    private MainWindow? _window;

    public App()
    {
        InitializeComponent();
        UnhandledException += (_, e) =>
        {
            // Keep the browser alive on unexpected UI exceptions and leave a trace for debugging.
            try
            {
                File.AppendAllText(Path.Combine(AppPaths.Default.Root, "errors.log"),
                    $"{DateTimeOffset.Now:u} {e.Exception}{Environment.NewLine}");
            }
            catch (IOException) { }
            e.Handled = true;
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        var viewModel = new BrowserViewModel(AppPaths.Default, DispatcherQueue.GetForCurrentThread());
        _window = new MainWindow(viewModel);
        _window.Activate();
    }
}
