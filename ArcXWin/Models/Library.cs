namespace ArcXWin.Models;

/// <summary>A bookmark (Url set) or a folder (Children set).</summary>
public sealed class BookmarkNode
{
    public string Name { get; set; } = "";
    public string? Url { get; set; }
    public List<BookmarkNode>? Children { get; set; }
}

public sealed record HistoryEntry(string Url, string Title, int Visits, DateTime LastVisit);
