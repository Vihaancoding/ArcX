using ArcX.Core.Models;

namespace ArcX.Core.Services;

/// <summary>Decides whether command bar input is a URL or a search, like the macOS URLParser.</summary>
public static class UrlParser
{
    private static readonly HashSet<string> DirectSchemes = new(StringComparer.OrdinalIgnoreCase)
    {
        "http", "https", "file", "about", "data", "edge", "view-source"
    };

    /// <summary>Returns a URL if the input looks like one, otherwise null (meaning: search).</summary>
    public static string? TryParse(string? raw)
    {
        var input = raw?.Trim() ?? "";
        if (input.Length == 0) return null;

        var colon = input.IndexOf(':');
        if (colon > 0 && DirectSchemes.Contains(input[..colon]))
        {
            if (!Uri.TryCreate(input, UriKind.Absolute, out var direct)) return null;
            if (direct.Scheme is "http" or "https") return string.IsNullOrEmpty(direct.Host) ? null : direct.AbsoluteUri;
            return input;
        }

        if (input.Contains(' ')) return null;

        if (!Uri.TryCreate("https://" + input, UriKind.Absolute, out var candidate) || string.IsNullOrEmpty(candidate.Host))
            return null;

        var host = candidate.Host;
        if (host == "localhost" || IsIPv4(host))
            return Uri.TryCreate("http://" + input, UriKind.Absolute, out var local) ? local.AbsoluteUri : null;

        var labels = host.Split('.');
        if (labels.Length < 2) return null;
        var tld = labels[^1];
        if (tld.Length < 2) return null;
        if (!tld.All(char.IsLetter) && !tld.StartsWith("xn--", StringComparison.Ordinal)) return null;
        return candidate.AbsoluteUri;
    }

    public static string Destination(string input, SearchEngineKind engine) =>
        TryParse(input) ?? SearchEngines.SearchUrl(engine, input);

    public static string? Host(string? url) =>
        url != null && Uri.TryCreate(url, UriKind.Absolute, out var uri) && !string.IsNullOrEmpty(uri.Host) ? uri.Host : null;

    /// <summary>Host without a leading "www.", for compact display.</summary>
    public static string DisplayHost(string? url)
    {
        var host = Host(url);
        if (host == null) return url ?? "";
        return host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
    }

    private static bool IsIPv4(string host)
    {
        var parts = host.Split('.');
        return parts.Length == 4 && parts.All(p => int.TryParse(p, out var n) && n is >= 0 and <= 255);
    }
}
