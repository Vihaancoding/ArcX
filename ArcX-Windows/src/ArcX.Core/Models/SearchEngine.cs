using System.Text.Json.Serialization;

namespace ArcX.Core.Models;

[JsonConverter(typeof(JsonStringEnumConverter))]
public enum SearchEngineKind { Google, DuckDuckGo, Bing, Ecosia }

public static class SearchEngines
{
    public static string Name(SearchEngineKind kind) => kind switch
    {
        SearchEngineKind.DuckDuckGo => "DuckDuckGo",
        SearchEngineKind.Bing => "Bing",
        SearchEngineKind.Ecosia => "Ecosia",
        _ => "Google",
    };

    public static string SearchUrl(SearchEngineKind kind, string query)
    {
        var encoded = Uri.EscapeDataString(query.Trim());
        var prefix = kind switch
        {
            SearchEngineKind.DuckDuckGo => "https://duckduckgo.com/?q=",
            SearchEngineKind.Bing => "https://www.bing.com/search?q=",
            SearchEngineKind.Ecosia => "https://www.ecosia.org/search?q=",
            _ => "https://www.google.com/search?q=",
        };
        return prefix + encoded;
    }
}
