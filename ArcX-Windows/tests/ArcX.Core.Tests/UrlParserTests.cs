using ArcX.Core.Models;
using ArcX.Core.Services;

namespace ArcX.Core.Tests;

public class UrlParserTests
{
    [Theory]
    [InlineData("example.com", "https://example.com/")]
    [InlineData("https://github.com/Vihaancoding", "https://github.com/Vihaancoding")]
    [InlineData("localhost:3000", "http://localhost:3000/")]
    [InlineData("192.168.1.1", "http://192.168.1.1/")]
    [InlineData("xn--bcher-kva.example", "https://xn--bcher-kva.example/")]
    public void ParsesUrls(string input, string expected) => Assert.Equal(expected, UrlParser.TryParse(input));

    [Theory]
    [InlineData("hello world")]
    [InlineData("swift")]
    [InlineData("file.c")]
    [InlineData("")]
    public void TreatsOtherInputAsSearch(string input) => Assert.Null(UrlParser.TryParse(input));

    [Fact]
    public void GoogleIsTheDefaultSearch()
    {
        Assert.Equal(SearchEngineKind.Google, new AppSettings().SearchEngine);
        Assert.Equal("https://www.google.com/search?q=a%20%26%20b", UrlParser.Destination("a & b", SearchEngineKind.Google));
        Assert.StartsWith("https://duckduckgo.com/?q=", UrlParser.Destination("cats", SearchEngineKind.DuckDuckGo));
    }

    [Fact]
    public void DisplayHostDropsWww() => Assert.Equal("apple.com", UrlParser.DisplayHost("https://www.apple.com/mac"));
}
