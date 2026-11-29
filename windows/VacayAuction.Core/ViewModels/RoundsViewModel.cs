using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Rounds list (everyone) + create round (manager).</summary>
public sealed partial class RoundsViewModel : ViewModelBase
{
    private readonly Session _session;

    [ObservableProperty]
    private string newName = "";

    [ObservableProperty]
    private double newYear = DateTime.Today.Year + 1;

    [ObservableProperty]
    private double newMaxOffPerDay = 2;

    [ObservableProperty]
    private bool isEmpty;

    public RoundsViewModel(Session session)
    {
        _session = session;
    }

    public bool IsManager => _session.IsManager;

    public ObservableCollection<RoundItemViewModel> Rounds { get; } = new();

    public Task LoadAsync() => RunAsync(async () =>
    {
        var rounds = await _session.Api.GetRoundsAsync();
        Replace(rounds);
    });

    public Task CreateAsync() => RunAsync(async () =>
    {
        var name = NewName.Trim();
        if (name.Length == 0)
        {
            ShowError("Give the round a name.");
            return;
        }

        if (!TryGetWholeNumber(NewYear, 2000, 2100, out var year))
        {
            ShowError("Year must be between 2000 and 2100.");
            return;
        }

        if (!TryGetWholeNumber(NewMaxOffPerDay, 1, 1000, out var maxOff))
        {
            ShowError("Max off per day must be at least 1.");
            return;
        }

        await _session.Api.CreateRoundAsync(new CreateRoundRequest(name, year, maxOff));
        NewName = "";
        ClearError();

        var rounds = await _session.Api.GetRoundsAsync();
        Replace(rounds);
    });

    private void Replace(IEnumerable<Round> rounds)
    {
        var items = rounds
            .OrderByDescending(r => r.Year)
            .ThenByDescending(r => r.Id)
            .Select(RoundItemViewModel.From)
            .ToList();

        if (!items.SequenceEqual(Rounds))
        {
            Rounds.Clear();
            foreach (var item in items)
            {
                Rounds.Add(item);
            }
        }

        IsEmpty = Rounds.Count == 0;
    }
}
