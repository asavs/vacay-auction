using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;

namespace VacayAuction.Core.ViewModels;

/// <summary>Manager: everything that has happened, newest first.</summary>
public sealed partial class ActivityViewModel : ViewModelBase
{
    private readonly Session _session;

    [ObservableProperty]
    private bool isEmpty;

    public ActivityViewModel(Session session)
    {
        _session = session;
    }

    public ObservableCollection<ActivityItemViewModel> Events { get; } = new();

    public Task LoadAsync() => RunAsync(async () =>
    {
        var events = await _session.Api.GetEventsAsync();
        Events.Clear();
        foreach (var e in events)
        {
            Events.Add(new ActivityItemViewModel(e.Id, e.Summary, Display.Timestamp(e.At)));
        }

        IsEmpty = Events.Count == 0;
        ClearError();
    });
}
