using System.Text.Json;

namespace ArcX.Core.Services;

/// <summary>Atomic JSON persistence. Writes go to a temp file that replaces the target, so a crash
/// mid-write never leaves a truncated session.</summary>
public static class JsonStore
{
    public static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull,
    };

    private static readonly SemaphoreSlim WriteLock = new(1, 1);

    public static T? Load<T>(string path) where T : class
    {
        try
        {
            if (!File.Exists(path)) return null;
            using var stream = File.OpenRead(path);
            return JsonSerializer.Deserialize<T>(stream, Options);
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or NotSupportedException)
        {
            // A corrupt file is moved aside instead of being silently overwritten.
            TryBackup(path);
            return null;
        }
    }

    public static void Save<T>(string path, T value)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(value, Options);
        WriteLock.Wait();
        try { WriteAtomically(path, bytes); }
        finally { WriteLock.Release(); }
    }

    public static async Task SaveAsync<T>(string path, T value)
    {
        // Serialize on the caller's thread (it owns the objects), write on a worker.
        var bytes = JsonSerializer.SerializeToUtf8Bytes(value, Options);
        await WriteLock.WaitAsync().ConfigureAwait(false);
        try { await Task.Run(() => WriteAtomically(path, bytes)).ConfigureAwait(false); }
        finally { WriteLock.Release(); }
    }

    private static void WriteAtomically(string path, byte[] bytes)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + ".tmp";
        File.WriteAllBytes(temp, bytes);
        File.Move(temp, path, overwrite: true);
    }

    private static void TryBackup(string path)
    {
        try
        {
            if (File.Exists(path)) File.Copy(path, path + ".corrupt", overwrite: true);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
