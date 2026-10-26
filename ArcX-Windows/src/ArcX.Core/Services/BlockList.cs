namespace ArcX.Core.Services;

/// <summary>Host-based ad/tracker list. Used by the app's WebResourceRequested filter; no
/// JavaScript is ever injected into pages.</summary>
public sealed class BlockList
{
    private readonly HashSet<string> _domains;

    public BlockList(IEnumerable<string> domains)
    {
        _domains = new HashSet<string>(
            domains.Select(d => d.Trim().TrimStart('.').ToLowerInvariant())
                   .Where(d => d.Length > 0 && !d.StartsWith('#')),
            StringComparer.Ordinal);
    }

    public IReadOnlyCollection<string> Domains => _domains;

    public static BlockList LoadBundled()
    {
        using var stream = typeof(BlockList).Assembly.GetManifestResourceStream("ArcX.Core.blocklist.txt")
            ?? throw new InvalidOperationException("Bundled blocklist is missing.");
        using var reader = new StreamReader(stream);
        var lines = new List<string>();
        while (reader.ReadLine() is { } line) lines.Add(line);
        return new BlockList(lines);
    }

    /// <summary>The listed domain that matches <paramref name="host"/> or one of its parents.</summary>
    public string? Match(string? host)
    {
        if (string.IsNullOrEmpty(host)) return null;
        var h = host.ToLowerInvariant().TrimEnd('.');
        while (true)
        {
            if (_domains.Contains(h)) return h;
            var dot = h.IndexOf('.');
            if (dot < 0) return null;
            h = h[(dot + 1)..];
        }
    }

    /// <summary>True when the request should be blocked: its host is listed and it is third-party
    /// to the top-level page (visiting a listed site directly still works).</summary>
    public bool ShouldBlock(string requestUrl, string? pageUrl)
    {
        if (!Uri.TryCreate(requestUrl, UriKind.Absolute, out var request)) return false;
        if (request.Scheme is not ("http" or "https" or "ws" or "wss")) return false;
        if (Match(request.Host) is null) return false;
        var pageHost = UrlParser.Host(pageUrl);
        if (pageHost is null) return true;
        return !string.Equals(RegistrableDomain(pageHost), RegistrableDomain(request.Host), StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>WebView2 URI filters covering every listed domain and its subdomains.</summary>
    public IEnumerable<string> WebView2Filters() =>
        _domains.SelectMany(d => new[] { $"*://{d}/*", $"*://*.{d}/*" });

    // Small multi-label public-suffix set; enough for first-party checks on common sites.
    private static readonly HashSet<string> TwoLabelSuffixes = new(StringComparer.OrdinalIgnoreCase)
    {
        "co.uk", "org.uk", "ac.uk", "gov.uk", "co.jp", "ne.jp", "or.jp", "com.au", "net.au", "org.au",
        "co.nz", "co.in", "co.kr", "co.za", "com.br", "com.mx", "com.cn", "com.tw", "com.hk", "com.sg",
        "com.tr", "com.ar", "github.io", "blogspot.com", "azurewebsites.net", "cloudfront.net", "herokuapp.com",
    };

    public static string RegistrableDomain(string host)
    {
        var labels = host.ToLowerInvariant().TrimEnd('.').Split('.');
        if (labels.Length <= 2) return string.Join('.', labels);
        var lastTwo = labels[^2] + "." + labels[^1];
        return TwoLabelSuffixes.Contains(lastTwo) ? labels[^3] + "." + lastTwo : lastTwo;
    }
}
