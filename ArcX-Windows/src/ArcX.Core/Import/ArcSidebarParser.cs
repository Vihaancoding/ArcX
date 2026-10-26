using System.Text.Json;
using System.Text.Json.Nodes;
using ArcX.Core.Models;

namespace ArcX.Core.Import;

public sealed record ParsedArcTab(string Title, string Url, string? Folder);

public sealed record ParsedArcSpace(string Id, string Name, string? ColorHex, string? Icon, string Profile,
                                    List<ParsedArcTab> Pinned, List<ParsedArcTab> Unpinned);

public sealed class ParsedArcSidebar
{
    public List<ParsedArcSpace> Spaces { get; } = new();
    public List<ParsedArcTab> Favorites { get; } = new();
    public Dictionary<string, int> Skipped { get; } = new();
    public List<string> Warnings { get; } = new();
}

public sealed class ArcImportException(string message) : Exception(message);

/// <summary>Defensive parser for Arc's StorableSidebar.json, ported from ArcX for macOS.
/// Arc for Windows writes the same structure (sidebar.containers[].spaces/items, items with
/// childrenIds and data.tab.savedURL). The format is undocumented and changes between versions,
/// so every field is optional and unknown item kinds are counted as skipped.</summary>
public sealed class ArcSidebarParser
{
    private readonly Dictionary<string, JsonObject> _items = new();
    private readonly HashSet<string> _visited = new();
    private readonly ParsedArcSidebar _result = new();

    public static ParsedArcSidebar Parse(string json)
    {
        JsonNode? root;
        try
        {
            root = JsonNode.Parse(json, documentOptions: new JsonDocumentOptions { AllowTrailingCommas = true });
        }
        catch (JsonException ex)
        {
            throw new ArcImportException($"StorableSidebar.json isn't valid JSON ({ex.Message}).");
        }
        if (root is not JsonObject obj)
            throw new ArcImportException("StorableSidebar.json has an unexpected top-level structure.");
        var parser = new ArcSidebarParser();
        parser.Run(obj);
        return parser._result;
    }

    private void Run(JsonObject root)
    {
        var containers = FindContainers(root);
        if (containers.Count == 0)
        {
            _result.Warnings.Add("No sidebar containers found. This Arc version may use a newer format.");
            return;
        }

        var rawSpaces = new List<(string Id, JsonObject Space)>();
        var seenSpaces = new HashSet<string>();
        foreach (var container in containers)
        {
            foreach (var (id, item) in KeyedObjects(container["items"]))
                _items.TryAdd(id, item);
            foreach (var (id, space) in KeyedObjects(container["spaces"]))
                if (seenSpaces.Add(id)) rawSpaces.Add((id, space));
        }

        // Favorites ("top apps") are global in Arc.
        foreach (var (id, item) in _items.OrderBy(p => p.Key, StringComparer.Ordinal))
        {
            if (item["data"]?["itemContainer"]?["containerType"] is not JsonObject type || type["topApps"] is null) continue;
            _visited.Add(id);
            var favorites = new List<ParsedArcTab>();
            foreach (var child in Children(item)) Collect(child, new List<string>(), 0, favorites);
            _result.Favorites.AddRange(favorites.Select(f => f with { Folder = null }));
        }

        for (var index = 0; index < rawSpaces.Count; index++)
        {
            var (spaceId, raw) = rawSpaces[index];
            var name = NonEmpty(Str(raw["title"])) ?? $"Space {index + 1}";
            var (pinnedIds, unpinnedIds) = ContainerIds(raw);

            if (pinnedIds.Count == 0 && unpinnedIds.Count == 0)
            {
                // Fallback: containers that point back at this space.
                foreach (var (id, item) in _items)
                {
                    if (item["data"]?["itemContainer"]?["containerType"]?["spaceItems"] is JsonObject spaceItems &&
                        Str(spaceItems["_0"]) == spaceId)
                        pinnedIds.Add(id);
                }
                if (pinnedIds.Count == 0) _result.Warnings.Add($"Space \"{name}\" has no recognizable tab containers.");
            }

            var pinned = new List<ParsedArcTab>();
            foreach (var containerId in pinnedIds)
            {
                if (!_items.TryGetValue(containerId, out var container))
                {
                    _result.Warnings.Add($"Space \"{name}\" references a missing pinned container.");
                    continue;
                }
                _visited.Add(containerId);
                foreach (var child in Children(container)) Collect(child, new List<string>(), 0, pinned);
            }

            var unpinned = new List<ParsedArcTab>();
            foreach (var containerId in unpinnedIds)
            {
                if (!_items.TryGetValue(containerId, out var container)) continue;
                _visited.Add(containerId);
                foreach (var child in Children(container)) Collect(child, new List<string>(), 0, unpinned);
            }
            // Folders only make sense for pinned tabs in ArcX; flatten unpinned ones.
            unpinned = unpinned.Select(t => t with { Folder = null }).ToList();

            var customInfo = raw["customInfo"] as JsonObject;
            _result.Spaces.Add(new ParsedArcSpace(spaceId, name,
                FindColor(customInfo?["windowTheme"]) ?? FindColor(customInfo),
                Icon(customInfo), Profile(raw), pinned, unpinned));
        }
    }

    private void Collect(string id, List<string> path, int depth, List<ParsedArcTab> output)
    {
        if (depth >= 40 || !_visited.Add(id) || !_items.TryGetValue(id, out var item)) return;
        var data = item["data"] as JsonObject ?? new JsonObject();

        if (data["tab"] is JsonObject tab)
        {
            var url = Str(tab["savedURL"]) ?? Str(tab["url"]);
            if (url is null || !Uri.TryCreate(url, UriKind.Absolute, out var uri))
            {
                Skip("Tabs without a usable URL");
                return;
            }
            var title = NonEmpty(Str(item["title"])) ?? NonEmpty(Str(tab["savedTitle"])) ?? uri.Host;
            if (string.IsNullOrEmpty(title)) title = url;
            output.Add(new ParsedArcTab(title, url, path.Count == 0 ? null : string.Join(" / ", path)));
        }
        else if (data["list"] is not null)
        {
            var name = NonEmpty(Str(item["title"])) ?? "Folder";
            var childPath = new List<string>(path) { name };
            foreach (var child in Children(item)) Collect(child, childPath, depth + 1, output);
        }
        else if (data["splitView"] is not null)
        {
            Skip("Split views (their tabs were imported individually)");
            foreach (var child in Children(item)) Collect(child, path, depth + 1, output);
        }
        else if (data["itemContainer"] is not null)
        {
            foreach (var child in Children(item)) Collect(child, path, depth + 1, output);
        }
        else
        {
            var kind = data.Select(p => p.Key).OrderBy(k => k, StringComparer.Ordinal).FirstOrDefault() ?? "unknown";
            Skip(kind switch
            {
                "easel" => "Easels",
                "arcDocument" or "note" or "notes" => "Notes",
                "space" => "Nested space references",
                _ => $"Unsupported sidebar items (\"{kind}\")",
            });
        }
    }

    private void Skip(string label) => _result.Skipped[label] = _result.Skipped.GetValueOrDefault(label) + 1;

    private static List<JsonObject> FindContainers(JsonObject root)
    {
        if (root["sidebar"]?["containers"] is JsonArray containers)
        {
            var list = containers.OfType<JsonObject>().ToList();
            if (list.Count > 0) return list;
        }
        if (root["containers"] is JsonArray top) return top.OfType<JsonObject>().ToList();
        if (root["spaces"] is not null || root["items"] is not null) return new List<JsonObject> { root };
        return new List<JsonObject>();
    }

    /// <summary>Arc stores collections either as alternating ["id", {object}, …] arrays or as
    /// objects keyed by id. Accept both.</summary>
    internal static List<(string Id, JsonObject Item)> KeyedObjects(JsonNode? value)
    {
        var result = new List<(string, JsonObject)>();
        if (value is JsonArray array)
        {
            string? pending = null;
            foreach (var element in array)
            {
                if (element is JsonValue v && v.TryGetValue<string>(out var id)) pending = id;
                else if (element is JsonObject obj)
                {
                    if ((Str(obj["id"]) ?? pending) is { } key) result.Add((key, obj));
                    pending = null;
                }
            }
        }
        else if (value is JsonObject dict)
        {
            foreach (var (key, node) in dict.OrderBy(p => p.Key, StringComparer.Ordinal))
                if (node is JsonObject obj) result.Add((Str(obj["id"]) ?? key, obj));
        }
        return result;
    }

    private static IEnumerable<string> Children(JsonObject item)
    {
        var node = item["childrenIds"] ?? item["childrenIDs"];
        return node is JsonArray array ? array.Select(Str).OfType<string>().ToList() : Enumerable.Empty<string>();
    }

    private static (List<string> Pinned, List<string> Unpinned) ContainerIds(JsonObject space)
    {
        var pinned = new List<string>();
        var unpinned = new List<string>();
        foreach (var key in new[] { "containerIDs", "newContainerIDs" })
        {
            if (space[key] is not JsonArray array) continue;
            var i = 0;
            while (i < array.Count)
            {
                var marker = array[i];
                var kind = Str(marker) ?? (marker as JsonObject)?.Select(p => p.Key).FirstOrDefault();
                if (kind is "pinned" or "unpinned" && i + 1 < array.Count && Str(array[i + 1]) is { } id)
                {
                    var target = kind == "pinned" ? pinned : unpinned;
                    if (!target.Contains(id)) target.Add(id);
                    i += 2;
                }
                else i++;
            }
        }
        return (pinned, unpinned);
    }

    private static string Profile(JsonObject space)
    {
        if (space["profile"]?["custom"] is not JsonObject custom) return "Default";
        var inner = custom["_0"] as JsonObject ?? custom;
        return NonEmpty(Str(inner["directoryBasename"])) ?? "Default";
    }

    private static string? Icon(JsonObject? customInfo)
    {
        if (customInfo?["iconType"] is not JsonObject iconType) return null;
        foreach (var key in new[] { "emoji_v2", "emoji" })
        {
            var node = iconType[key];
            if (NonEmpty(Str(node)) is { } emoji) return emoji;
            if (node is JsonValue v && v.TryGetValue<double>(out var number) && number > 0 && number <= 0x10FFFF)
            {
                try { return char.ConvertFromUtf32((int)number); }
                catch (ArgumentOutOfRangeException) { }
            }
        }
        return NonEmpty(Str(iconType["icon"]));
    }

    /// <summary>Depth-first search for the first {red, green, blue} object.</summary>
    private static string? FindColor(JsonNode? value, int depth = 0)
    {
        if (depth >= 14 || value is null) return null;
        if (value is JsonObject obj)
        {
            if (Num(obj["red"]) is { } r && Num(obj["green"]) is { } g && Num(obj["blue"]) is { } b)
            {
                var scale = Math.Max(r, Math.Max(g, b)) > 1 ? 255.0 : 1.0;
                return SpacePalette.ToHex(r / scale, g / scale, b / scale);
            }
            foreach (var (_, child) in obj.OrderBy(p => p.Key, StringComparer.Ordinal))
                if (FindColor(child, depth + 1) is { } found) return found;
        }
        else if (value is JsonArray array)
        {
            foreach (var child in array)
                if (FindColor(child, depth + 1) is { } found) return found;
        }
        return null;
    }

    private static string? Str(JsonNode? node) =>
        node is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;

    private static double? Num(JsonNode? node) =>
        node is JsonValue v && v.TryGetValue<double>(out var d) ? d : null;

    internal static string? NonEmpty(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();
}

/// <summary>Parses Chromium's "Bookmarks" JSON file.</summary>
public static class ChromiumBookmarksParser
{
    public static List<Bookmark> Parse(string json)
    {
        if (JsonNode.Parse(json) is not JsonObject root || root["roots"] is not JsonObject roots)
            throw new ArcImportException("Bookmarks file has an unexpected structure.");
        var output = new List<Bookmark>();
        foreach (var (_, node) in roots.OrderBy(p => p.Key, StringComparer.Ordinal))
            Walk(node, new List<string>(), 0, output);
        return output;
    }

    private static void Walk(JsonNode? value, List<string> path, int depth, List<Bookmark> output)
    {
        if (depth >= 40 || value is not JsonObject node) return;
        var type = node["type"]?.GetValue<string>();
        var name = ArcSidebarParser.NonEmpty(node["name"] is JsonValue n && n.TryGetValue<string>(out var s) ? s : null);
        if (type == "url")
        {
            var url = node["url"] is JsonValue u && u.TryGetValue<string>(out var us) ? us : null;
            if (url is null || !Uri.TryCreate(url, UriKind.Absolute, out var uri)) return;
            output.Add(new Bookmark { Title = name ?? uri.Host, Url = url, Folder = path.Count == 0 ? null : string.Join(" / ", path) });
        }
        else if (node["children"] is JsonArray children)
        {
            var childPath = depth == 0 ? path : new List<string>(path) { name ?? "Folder" };
            foreach (var child in children) Walk(child, childPath, depth + 1, output);
        }
    }
}
