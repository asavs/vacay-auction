using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

public sealed class RoundsViewModel : ViewModelBase
{
    private readonly Session _session;
    public YearHome? Home { get; private set; }

    public RoundsViewModel(Session session) => _session = session;

    public Task<bool> LoadAsync() => RunAsync(async () =>
    {
        Home = await _session.Api.GetYearHomeAsync();
        ClearError();
    }, showBusy: false);

    public Task<Round> CreateAsync(string name, int year, int limit) =>
        _session.Api.CreateRoundAsync(new CreateRoundRequest(string.IsNullOrWhiteSpace(name) ? $"{year} vacation bid" : name.Trim(), year, limit));
}
