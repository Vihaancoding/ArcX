using ArcX.ViewModels;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace ArcX.Views;

/// <summary>Debug view of per-tab memory and sleep state (Ctrl+Alt+M). It refreshes only when asked.</summary>
public sealed partial class MemoryWindow : Window
{
    public MemoryWindow(MemoryViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();
        if (MicaController.IsSupported()) SystemBackdrop = new MicaBackdrop();
        else Root.Background = Helpers.Ui.Resource<Brush>("ArcWindowFallbackBrush", new SolidColorBrush(Microsoft.UI.Colors.WhiteSmoke));
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBar);
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1100, 700));
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "ArcX.ico"));
    }

    public MemoryViewModel ViewModel { get; }
}
