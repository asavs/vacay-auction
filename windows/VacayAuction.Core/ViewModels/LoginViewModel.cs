using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Api;

namespace VacayAuction.Core.ViewModels;

/// <summary>"Who are you?" picker. GET /api/staff needs no X-Staff-Id.</summary>
public sealed partial class LoginViewModel : ViewModelBase
{
    private readonly Session _session;

    [ObservableProperty]
    private string baseUrl = "";

    [ObservableProperty]
    private bool isEmpty;

    [ObservableProperty]
    private Uri artworkUri;

    public LoginViewModel(Session session)
    {
        _session = session;
        artworkUri = new Uri(session.Api.BaseUri, "art/lake.jpg");
        BaseUrl = session.Api.BaseUri.ToString().TrimEnd('/');
    }

    public ObservableCollection<StaffItemViewModel> People { get; } = new();

    public Task LoadAsync() => RunAsync(async () =>
    {
        _session.Api.SetBaseUrl(BaseUrl);
        ArtworkUri = new Uri(_session.Api.BaseUri, "art/lake.jpg");
        var staff = await _session.Api.GetStaffAsync();

        People.Clear();
        foreach (var s in staff.OrderBy(x => x.SeniorityRank))
        {
            People.Add(StaffItemViewModel.From(s));
        }

        IsEmpty = People.Count == 0;
        ClearError();
    });

    /// <summary>Selects a user, then confirms the id with GET /api/me.</summary>
    public Task<bool> SignInAsync(StaffItemViewModel item) => RunAsync(async () =>
    {
        _session.SignOut();
        _session.Api.StaffId = item.Id;
        try
        {
            var me = await _session.Api.GetMeAsync();
            _session.SignIn(me);
        }
        catch (ApiException)
        {
            _session.SignOut();
            throw;
        }
    });
}
