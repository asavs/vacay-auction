using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Api;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>The result of trying to sign in: the passcode may be the only thing missing.</summary>
public enum SignInOutcome
{
    Success,
    PasscodeRequired,
    Failed,
}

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

    /// <summary>Ask to be added to the list; the manager approves it later.</summary>
    public Task<bool> JoinAsync(string name, string email) => RunAsync(async () =>
    {
        var trimmed = name.Trim();
        if (trimmed.Length == 0)
        {
            ShowError("Enter your name.");
            return;
        }

        var request = await _session.Api.JoinAsync(new JoinRequestRequest(trimmed, email.Trim()));
        ClearError();
        ShowStatus($"Sent. {request.Name} will appear once the manager approves.");
    });

    /// <summary>
    /// Selects a user, then confirms the id with GET /api/me. A manager with a
    /// passcode set answers 401 "manager passcode required" until one is given.
    /// </summary>
    public async Task<SignInOutcome> SignInAsync(StaffItemViewModel item, string? passcode = null)
    {
        _session.SignOut();
        _session.Api.StaffId = item.Id;
        if (!string.IsNullOrWhiteSpace(passcode))
        {
            _session.Api.Passcode = passcode.Trim();
        }

        try
        {
            var me = await _session.Api.GetMeAsync();
            _session.SignIn(me, passcode);
            ClearError();
            return SignInOutcome.Success;
        }
        catch (ApiException ex) when (ApiClient.IsPasscodeRequired(ex))
        {
            _session.SignOut();
            return SignInOutcome.PasscodeRequired;
        }
        catch (ApiException ex)
        {
            _session.SignOut();
            ShowError(ex.Message);
            return SignInOutcome.Failed;
        }
        catch (Exception ex)
        {
            _session.SignOut();
            ShowError("Unexpected error: " + ex.Message);
            return SignInOutcome.Failed;
        }
    }
}
