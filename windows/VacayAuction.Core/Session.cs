using VacayAuction.Core.Api;
using VacayAuction.Core.Models;

namespace VacayAuction.Core;

/// <summary>Who is "logged in" (prototype auth: just a staff id header).</summary>
public sealed class Session
{
    public Session(ApiClient api)
    {
        Api = api;
    }

    public ApiClient Api { get; }

    public Staff? CurrentUser { get; private set; }

    public bool IsManager => CurrentUser?.Role == StaffRole.Manager;

    public void SignIn(Staff staff)
    {
        CurrentUser = staff;
        Api.StaffId = staff.Id;
    }

    public void SignOut()
    {
        CurrentUser = null;
        Api.StaffId = null;
    }
}
