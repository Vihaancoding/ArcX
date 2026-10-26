using ArcX.Core.Models;
using ArcX.Core.Services;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace ArcX.Helpers;

/// <summary>Pure functions for x:Bind function bindings (compile-time checked, no converters).</summary>
public static class Ui
{
    public static Visibility Visible(bool value) => value ? Visibility.Visible : Visibility.Collapsed;
    public static Visibility Collapsed(bool value) => value ? Visibility.Collapsed : Visibility.Visible;
    public static Visibility VisibleIfText(string? value) => string.IsNullOrEmpty(value) ? Visibility.Collapsed : Visibility.Visible;
    public static Visibility VisibleIfAny(int count) => count > 0 ? Visibility.Visible : Visibility.Collapsed;
    public static bool Not(bool value) => !value;
    public static Visibility VisibleIfNeither(bool a, bool b) => a || b ? Visibility.Collapsed : Visibility.Visible;
    public static double SpaceIconOpacity(bool isCurrent) => isCurrent ? 1.0 : 0.55;
    public static SolidColorBrush SpaceChipBrush(string? hex) => TintBrush(hex, 0.18);
    public static SolidColorBrush SpaceButtonBrush(string? hex) => TintBrush(hex, 0.12);

    /// <summary>Looks up an app resource (including merged and theme dictionaries) without throwing.</summary>
    public static T Resource<T>(string key, T fallback) =>
        Application.Current.Resources.TryGetValue(key, out var value) && value is T typed ? typed : fallback;

    public static Color ColorFromHex(string? hex)
    {
        return SpacePalette.TryParse(hex, out var r, out var g, out var b)
            ? Color.FromArgb(255, r, g, b)
            : Color.FromArgb(255, 0x7C, 0x5C, 0xFF);
    }

    public static Color ColorFromHex(string? hex, byte alpha)
    {
        var c = ColorFromHex(hex);
        return Color.FromArgb(alpha, c.R, c.G, c.B);
    }

    public static SolidColorBrush Brush(string? hex) => new(ColorFromHex(hex));

    public static SolidColorBrush TintBrush(string? hex, double opacity) => new(ColorFromHex(hex)) { Opacity = opacity };

    /// <summary>Space icon text: a Fluent glyph for known keys, otherwise the emoji itself.</summary>
    public static string SpaceIconText(string? icon) => SpaceIcons.Display(icon ?? "");

    public static FontFamily SpaceIconFont(string? icon) =>
        SpaceIcons.IsGlyph(icon ?? "") || string.IsNullOrEmpty(icon)
            ? Resource("SymbolThemeFontFamily", new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"))
            : new FontFamily("Segoe UI Emoji");

    public static string Host(string? url) => UrlParser.DisplayHost(url);

    public static string Percent(double zoom) => $"{Math.Round(zoom * 100)}%";

    public static string Bytes(long bytes) => Formatting.Bytes(bytes);

    public static Visibility VisibleIfNull(object? value) => value is null ? Visibility.Visible : Visibility.Collapsed;
    public static Visibility VisibleIfNotNull(object? value) => value is null ? Visibility.Collapsed : Visibility.Visible;
    public static string ReloadGlyph(bool isLoading) => isLoading ? Glyphs.Stop : Glyphs.Refresh;
    public static double ProgressValue(double fraction) => Math.Clamp(fraction, 0, 1) * 100;
    public static Thickness Indent(bool indented) => new(indented ? 18 : 0, 0, 0, 0);
    public static string Plural(int count, string singular) => count == 1 ? $"1 {singular}" : $"{count} {singular}s";
    public static Visibility VisibleAndAny(bool value, int count) => value && count > 0 ? Visibility.Visible : Visibility.Collapsed;

    public static SolidColorBrush Transparent { get; } = new(Colors.Transparent);
}

/// <summary>Segoe Fluent Icons / MDL2 glyphs used across the UI (the counterpart of SF Symbols).</summary>
public static class Glyphs
{
    public const string Back = "";
    public const string Forward = "";
    public const string Refresh = "";
    public const string Stop = "";
    public const string Add = "";
    public const string Close = "";
    public const string Search = "";
    public const string Pin = "";
    public const string Unpin = "";
    public const string Star = "";
    public const string Link = "";
    public const string Split = "";
    public const string Sidebar = "";
    public const string History = "";
    public const string Download = "";
    public const string Settings = "";
    public const string Memory = "";
    public const string Folder = "";
    public const string FolderOpen = "";
    public const string ChevronDown = "";
    public const string ChevronRight = "";
    public const string Volume = "";
    public const string Mute = "";
    public const string Sleep = "";
    public const string Find = "";
    public const string ZoomIn = "";
    public const string ZoomOut = "";
    public const string Undo = "";
    public const string Stack = "";
    public const string Edit = "";
    public const string Delete = "";
    public const string Import = "";
    public const string Globe = "";
    public const string More = "";
    public const string Shield = "";
    public const string Copy = "";
    public const string Duplicate = "";
}
