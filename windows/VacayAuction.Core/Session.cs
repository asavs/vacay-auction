using VacayAuction.Core.Api;
using VacayAuction.Core.Models;

namespace VacayAuction.Core;

/// <summary>Who is "logged in" (prototype auth: a staff id header, plus the manager's passcode when one is set).</summary>
public sealed class Session
{
    public Session(ApiClient api)
    {
        Api = api;
    }

    public ApiClient Api { get; }

    public Staff? CurrentUser { get; private set; }

    public bool IsManager => CurrentUser?.Role == StaffRole.Manager;

    public void SignIn(Staff staff, string? passcode = null)
    {
        CurrentUser = staff;
        Api.StaffId = staff.Id;
        Api.Passcode = string.IsNullOrWhiteSpace(passcode) ? null : passcode.Trim();
    }

    public void SignOut()
    {
        CurrentUser = null;
        Api.StaffId = null;
        Api.Passcode = null;
    }

    /// <summary>Remember a passcode the manager just set (or clear it).</summary>
    public void UpdatePasscode(string? passcode)
    {
        Api.Passcode = string.IsNullOrWhiteSpace(passcode) ? null : passcode.Trim();
    }
}
