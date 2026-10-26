using ArcX.Core.Services;

namespace ArcX.Core.Tests;

public class BlockListTests
{
    private readonly BlockList _list = BlockList.LoadBundled();

    [Fact]
    public void BundledListLoads()
    {
        Assert.True(_list.Domains.Count >= 80);
        Assert.DoesNotContain(_list.Domains, d => d.StartsWith('#'));
    }

    [Fact]
    public void MatchesSubdomains()
    {
        Assert.Equal("doubleclick.net", _list.Match("securepubads.g.doubleclick.net"));
        Assert.Null(_list.Match("notdoubleclick.net"));
        Assert.Null(_list.Match("example.com"));
    }

    [Fact]
    public void BlocksOnlyThirdPartyRequests()
    {
        Assert.True(_list.ShouldBlock("https://www.google-analytics.com/analytics.js", "https://news.example.com/"));
        Assert.False(_list.ShouldBlock("https://www.hotjar.com/pricing", "https://www.hotjar.com/"));
        Assert.False(_list.ShouldBlock("https://cdn.example.com/app.js", "https://example.com/"));
    }

    [Fact]
    public void RegistrableDomainHandlesMultiLabelSuffixes()
    {
        Assert.Equal("bbc.co.uk", BlockList.RegistrableDomain("www.bbc.co.uk"));
        Assert.Equal("example.com", BlockList.RegistrableDomain("a.b.example.com"));
    }

    [Fact]
    public void ProducesWebView2Filters()
    {
        var filters = _list.WebView2Filters().ToList();
        Assert.Contains("*://doubleclick.net/*", filters);
        Assert.Contains("*://*.doubleclick.net/*", filters);
    }
}
