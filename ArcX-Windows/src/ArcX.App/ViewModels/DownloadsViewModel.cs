using System.Collections.ObjectModel;
using System.Diagnostics;
using ArcX.Core.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Microsoft.Web.WebView2.Core;

namespace ArcX.ViewModels;

public sealed partial class DownloadItemViewModel : ObservableObject
{
    private readonly CoreWebView2DownloadOperation? _operation;

    public DownloadItemViewModel(CoreWebView2DownloadOperation operation, string path)
    {
        _operation = operation;
        _path = path;
        Url = operation.Uri;
        _totalBytes = Math.Max(0, (long)operation.TotalBytesToReceive);
        StartedAt = DateTimeOffset.Now;
    }

    public string Url { get; }
    public DateTimeOffset StartedAt { get; }

    [ObservableProperty] [NotifyPropertyChangedFor(nameof(FileName))] private string _path;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(Fraction), nameof(StatusText))] private long _bytesReceived;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(Fraction), nameof(StatusText), nameof(IsIndeterminate))] private long _totalBytes;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(IsActive), nameof(StatusText), nameof(IsCompleted))] private CoreWebView2DownloadState _state = CoreWebView2DownloadState.InProgress;

    public string FileName => System.IO.Path.GetFileName(Path);
    public bool IsActive => State == CoreWebView2DownloadState.InProgress;
    public bool IsCompleted => State == CoreWebView2DownloadState.Completed;
    public bool IsIndeterminate => TotalBytes <= 0;
    public double Fraction => TotalBytes > 0 ? Math.Clamp((double)BytesReceived / TotalBytes, 0, 1) * 100 : 0;

    public string StatusText => State switch
    {
        CoreWebView2DownloadState.Completed => Formatting.Bytes(BytesReceived) + " · Done",
        CoreWebView2DownloadState.Interrupted => "Failed or cancelled",
        _ => TotalBytes > 0
            ? $"{Formatting.Bytes(BytesReceived)} of {Formatting.Bytes(TotalBytes)}"
            : Formatting.Bytes(BytesReceived),
    };

    [RelayCommand]
    private void Cancel()
    {
        try { _operation?.Cancel(); }
        catch (Exception) { }
    }

    [RelayCommand]
    private void Open()
    {
        if (!File.Exists(Path)) return;
        Process.Start(new ProcessStartInfo(Path) { UseShellExecute = true });
    }

    [RelayCommand]
    private void ShowInFolder()
    {
        if (File.Exists(Path)) Process.Start("explorer.exe", $"/select,\"{Path}\"");
        else if (Directory.Exists(System.IO.Path.GetDirectoryName(Path))) Process.Start("explorer.exe", $"\"{System.IO.Path.GetDirectoryName(Path)}\"");
    }
}

/// <summary>Downloads are handled by ArcX (the default WebView2 download flyout is suppressed) so
/// that tabs with running downloads are never put to sleep.</summary>
public sealed partial class DownloadsViewModel : ObservableObject
{
    public ObservableCollection<DownloadItemViewModel> Items { get; } = new();

    [ObservableProperty] private int _activeCount;

    public void Start(TabViewModel tab, CoreWebView2DownloadStartingEventArgs args)
    {
        args.Handled = true;
        var operation = args.DownloadOperation;
        var item = new DownloadItemViewModel(operation, args.ResultFilePath);
        Items.Insert(0, item);
        tab.ActiveDownloads++;
        ActiveCount++;

        operation.BytesReceivedChanged += (_, _) =>
        {
            item.BytesReceived = operation.BytesReceived;
            item.TotalBytes = Math.Max(0, (long)operation.TotalBytesToReceive);
        };
        operation.StateChanged += (_, _) =>
        {
            item.State = operation.State;
            item.Path = operation.ResultFilePath;
            if (operation.State != CoreWebView2DownloadState.InProgress && item.IsActive is false && _counted.Add(item))
            {
                tab.ActiveDownloads = Math.Max(0, tab.ActiveDownloads - 1);
                ActiveCount = Math.Max(0, ActiveCount - 1);
            }
        };
    }

    private readonly HashSet<DownloadItemViewModel> _counted = new();

    [RelayCommand]
    private void ClearFinished()
    {
        foreach (var item in Items.Where(i => !i.IsActive).ToList()) Items.Remove(item);
    }
}
