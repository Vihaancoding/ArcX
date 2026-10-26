using ArcX.Themes;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace ArcX.Views;

public sealed class CommandRowTemplateSelector : DataTemplateSelector
{
    public DataTemplate? HeaderTemplate { get; set; }
    public DataTemplate? ResultTemplate { get; set; }

    protected override DataTemplate? SelectTemplateCore(object item) =>
        item is CommandRowViewModel { IsHeader: true } ? HeaderTemplate : ResultTemplate;

    protected override DataTemplate? SelectTemplateCore(object item, DependencyObject container) => SelectTemplateCore(item);
}

/// <summary>Spotlight-style command bar overlay. Fully keyboard driven: type, ↑/↓, Enter, Esc.</summary>
public sealed partial class CommandBarView : UserControl
{
    public CommandBarView()
    {
        InitializeComponent();
    }

    public CommandBarViewModel ViewModel { get; private set; } = null!;

    public void Initialize(CommandBarViewModel viewModel)
    {
        ViewModel = viewModel;
        Bindings.Update();
        viewModel.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(CommandBarViewModel.OpenToken)) OnOpened();
            if (e.PropertyName == nameof(CommandBarViewModel.HighlightedIndex)) ScrollToHighlight();
        };
    }

    private void OnOpened()
    {
        DispatcherQueue.TryEnqueue(() =>
        {
            QueryBox.Focus(FocusState.Programmatic);
            QueryBox.SelectAll();
            Motion.PopIn(Panel);
        });
    }

    private void ScrollToHighlight()
    {
        var index = ViewModel.HighlightedIndex;
        if (index >= 0 && index < ViewModel.Rows.Count) Results.ScrollIntoView(ViewModel.Rows[index]);
    }

    private void OnQueryKeyDown(object sender, KeyRoutedEventArgs e)
    {
        switch (e.Key)
        {
            case VirtualKey.Down:
                ViewModel.Move(1);
                e.Handled = true;
                break;
            case VirtualKey.Up:
                ViewModel.Move(-1);
                e.Handled = true;
                break;
            case VirtualKey.Enter:
                ViewModel.ActivateHighlighted();
                e.Handled = true;
                break;
            case VirtualKey.Escape:
                ViewModel.Close();
                e.Handled = true;
                break;
        }
    }

    private void OnResultClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is CommandRowViewModel row) ViewModel.Activate(row);
    }

    private void OnScrimPressed(object sender, PointerRoutedEventArgs e) => ViewModel.Close();
}
