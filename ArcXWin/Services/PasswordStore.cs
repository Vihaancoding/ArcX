using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace ArcXWin.Services;

public sealed record SavedLogin(string Origin, string Username, string Password);

/// <summary>
/// Saved logins, encrypted at rest with Windows DPAPI (bound to this Windows user account).
/// The file is useless if copied to another account or machine.
/// </summary>
public static class PasswordStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("ArcX.passwords.v1");
    private static string FilePath => Path.Combine(SessionStore.DataFolder, "passwords.bin");

    public static List<SavedLogin> Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return new();
            var json = ProtectedData.Unprotect(File.ReadAllBytes(FilePath), Entropy, DataProtectionScope.CurrentUser);
            return JsonSerializer.Deserialize<List<SavedLogin>>(json) ?? new();
        }
        catch (Exception e) when (e is IOException or CryptographicException or JsonException) { return new(); }
    }

    public static void Save(List<SavedLogin> logins)
    {
        Directory.CreateDirectory(SessionStore.DataFolder);
        var blob = ProtectedData.Protect(JsonSerializer.SerializeToUtf8Bytes(logins), Entropy, DataProtectionScope.CurrentUser);
        var tmp = FilePath + ".tmp";
        File.WriteAllBytes(tmp, blob);
        File.Move(tmp, FilePath, overwrite: true);
    }

    /// <summary>Adds logins; an existing (origin, username) pair keeps the newer password.</summary>
    public static int Add(IEnumerable<SavedLogin> incoming)
    {
        var all = Load();
        var added = 0;
        foreach (var l in incoming)
        {
            var i = all.FindIndex(x => x.Origin == l.Origin && x.Username == l.Username);
            if (i >= 0) all[i] = l; else { all.Add(l); added++; }
        }
        Save(all);
        return added;
    }

    public static void Remove(SavedLogin login)
    {
        var all = Load();
        all.RemoveAll(x => x == login);
        Save(all);
    }
}
