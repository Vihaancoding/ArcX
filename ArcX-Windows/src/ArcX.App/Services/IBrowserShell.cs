using ArcX.ViewModels;

namespace ArcX.Services;

/// <summary>Window-level services the view model needs: placing web views, opening secondary
/// windows and dialogs. Implemented by MainWindow so view models stay free of window code.</summary>
public interface IBrowserShell : IWebViewPresenter
{
    /// <summary>Shows <paramref name="primary"/> (and the split partner) and hides every other web view.
    /// <paramref name="lingering"/> stays visible underneath for a moment so its snapshot can be taken.</summary>
    void ShowWebViews(TabViewModel? primary, TabViewModel? split, TabViewModel? lingering);
    void SpaceChanged(int direction);
    void ShowLibrary(string section);
    void ShowMemory();
    void ShowSettings();
    void EditSpace(SpaceViewModel? space);
    void ShowArcImport();
    void SetFullScreen(bool fullScreen);
    void CopyText(string text);
    void CloseWindow();
}
