using ArcX.Core.Models;
using ArcX.Helpers;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Shapes;

namespace ArcX.Views;

/// <summary>Create or edit a space: name, color and icon (a Fluent glyph or an emoji).</summary>
public sealed partial class SpaceEditorDialog : ContentDialog
{
    private readonly BrowserViewModel _browser;
    private readonly SpaceViewModel? _space;

    public SpaceEditorDialog(BrowserViewModel browser, SpaceViewModel? space)
    {
        _browser = browser;
        _space = space;
        InitializeComponent();
        Title = space is null ? "New Space" : "Edit Space";
        PrimaryButtonText = space is null ? "Create" : "Save";

        foreach (var hex in SpacePalette.Colors)
            ColorGrid.Items.Add(new GridViewItem { Content = new Ellipse { Width = 26, Height = 26, Fill = Ui.Brush(hex) }, Tag = hex });
        foreach (var (key, glyph) in SpaceIcons.Glyphs)
            IconGrid.Items.Add(new GridViewItem { Content = new FontIcon { Glyph = glyph, FontSize = 16 }, Tag = key, Width = 40, Height = 40 });

        var color = space?.ColorHex ?? SpacePalette.Colors[browser.Spaces.Count % SpacePalette.Colors.Length];
        var icon = space?.Icon ?? "star";
        NameBox.Text = space?.Name ?? "";
        ColorGrid.SelectedIndex = Math.Max(0, Array.IndexOf(SpacePalette.Colors, color));
        var iconIndex = SpaceIcons.Glyphs.Keys.ToList().IndexOf(icon);
        if (iconIndex >= 0) IconGrid.SelectedIndex = iconIndex;
        else EmojiBox.Text = icon;
        Loaded += (_, _) => NameBox.Focus(FocusState.Programmatic);
    }

    private void OnSave(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        var name = NameBox.Text.Trim();
        if (name.Length == 0) name = _space?.Name ?? $"Space {_browser.Spaces.Count + 1}";
        var color = (ColorGrid.SelectedItem as GridViewItem)?.Tag as string ?? SpacePalette.Colors[0];
        var emoji = EmojiBox.Text.Trim();
        var icon = emoji.Length > 0 ? emoji : (IconGrid.SelectedItem as GridViewItem)?.Tag as string ?? "star";
        if (_space is null) _browser.AddSpace(name, color, icon);
        else _browser.UpdateSpace(_space, name, color, icon);
    }
}
