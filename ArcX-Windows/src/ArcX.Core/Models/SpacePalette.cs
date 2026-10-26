namespace ArcX.Core.Models;

/// <summary>Space colors, the same eight as the macOS app.</summary>
public static class SpacePalette
{
    public static readonly string[] Colors =
    {
        "#7C5CFF", "#FF5C8A", "#FF8A3D", "#F5C542", "#3DD68C", "#2EB8E6", "#5C7CFF", "#8E8E93"
    };

    public static bool TryParse(string? hex, out byte r, out byte g, out byte b)
    {
        r = g = b = 0;
        if (string.IsNullOrWhiteSpace(hex)) return false;
        var s = hex.Trim().TrimStart('#');
        if (s.Length == 3) s = string.Concat(s.Select(c => new string(c, 2)));
        if (s.Length != 6 && s.Length != 8) return false;
        if (!uint.TryParse(s[..6], System.Globalization.NumberStyles.HexNumber, null, out var v)) return false;
        r = (byte)(v >> 16); g = (byte)(v >> 8); b = (byte)v;
        return true;
    }

    public static string ToHex(double r, double g, double b)
    {
        static int C(double x) => (int)Math.Round(Math.Clamp(x, 0, 1) * 255);
        return $"#{C(r):X2}{C(g):X2}{C(b):X2}";
    }
}

/// <summary>Space icons map to Segoe Fluent Icons glyphs. Anything else is shown as text (emoji).</summary>
public static class SpaceIcons
{
    public static readonly IReadOnlyDictionary<string, string> Glyphs = new Dictionary<string, string>
    {
        ["person"] = "",
        ["work"] = "",
        ["home"] = "",
        ["code"] = "",
        ["star"] = "",
        ["heart"] = "",
        ["globe"] = "",
        ["book"] = "",
        ["music"] = "",
        ["game"] = "",
        ["camera"] = "",
        ["shopping"] = "",
        ["school"] = "",
        ["flag"] = "",
        ["lightbulb"] = "",
        ["chat"] = "",
    };

    public static bool IsGlyph(string icon) => Glyphs.ContainsKey(icon);

    public static string Display(string icon) =>
        Glyphs.TryGetValue(icon, out var glyph) ? glyph : (string.IsNullOrWhiteSpace(icon) ? Glyphs["person"] : icon);
}
