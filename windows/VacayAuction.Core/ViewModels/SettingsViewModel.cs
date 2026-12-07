using CommunityToolkit.Mvvm.ComponentModel;

namespace VacayAuction.Core.ViewModels;

/// <summary>Manager settings: the sign-in passcode.</summary>
public sealed partial class SettingsViewModel : ViewModelBase
{
    private readonly Session _session;

    [ObservableProperty]
    private string passcode = "";

    public SettingsViewModel(Session session)
    {
        _session = session;
    }

    public Task SaveAsync() => RunAsync(async () =>
    {
        var trimmed = Passcode.Trim();
        await _session.Api.SetMyPasscodeAsync(trimmed.Length == 0 ? null : trimmed);
        _session.UpdatePasscode(trimmed);
        Passcode = "";
        ClearError();
        ShowStatus("Manager passcode saved.");
    });

    public Task TurnOffAsync() => RunAsync(async () =>
    {
        await _session.Api.SetMyPasscodeAsync(null);
        _session.UpdatePasscode(null);
        Passcode = "";
        ClearError();
        ShowStatus("Manager passcode turned off.");
    });
}
