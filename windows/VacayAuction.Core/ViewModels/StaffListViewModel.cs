using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Staff list, join requests waiting on the manager, add/edit/remove (manager).</summary>
public sealed partial class StaffListViewModel : ViewModelBase
{
    private readonly Session _session;

    [ObservableProperty]
    private string newName = "";

    [ObservableProperty]
    private string newEmail = "";

    [ObservableProperty]
    private double newSeniorityRank = 1;

    [ObservableProperty]
    private double newAllotmentDays = 10;

    [ObservableProperty]
    private bool newIsManager;

    [ObservableProperty]
    private bool hasJoinRequests;

    public StaffListViewModel(Session session)
    {
        _session = session;
    }

    public bool IsManager => _session.IsManager;

    public ObservableCollection<StaffItemViewModel> People { get; } = new();

    public ObservableCollection<JoinRequestItemViewModel> JoinRequests { get; } = new();

    public Task LoadAsync() => RunAsync(async () =>
    {
        await ReloadAsync();
    });

    public Task CreateAsync() => RunAsync(async () =>
    {
        var name = NewName.Trim();
        var email = NewEmail.Trim();
        if (name.Length == 0 || email.Length == 0)
        {
            ShowError("Name and email are required.");
            return;
        }

        if (!TryGetWholeNumber(NewSeniorityRank, 1, 100000, out var rank))
        {
            ShowError("Enter a seniority rank of 1 or more.");
            return;
        }

        if (!TryGetWholeNumber(NewAllotmentDays, 0, 366, out var allotment))
        {
            ShowError("Enter 0 to 366 vacation days.");
            return;
        }

        var role = NewIsManager ? StaffRole.Manager : StaffRole.Staff;
        await _session.Api.CreateStaffAsync(new CreateStaffRequest(name, email, rank, allotment, role));

        NewName = "";
        NewEmail = "";
        NewIsManager = false;
        ClearError();
        ShowStatus($"Added {name}.");

        await ReloadAsync();
    });

    public Task ApproveJoinAsync(JoinRequestItemViewModel request) => RunAsync(async () =>
    {
        await _session.Api.ApproveJoinAsync(request.Id);
        ShowStatus($"{request.Name} is on the list now.");
        await ReloadAsync();
    });

    public Task DeclineJoinAsync(JoinRequestItemViewModel request) => RunAsync(async () =>
    {
        await _session.Api.RejectJoinAsync(request.Id);
        ShowStatus($"Declined {request.Name}.");
        await ReloadAsync();
    });

    /// <summary>Saves the edit dialog's fields. Rank is only accepted while no round is open (the server checks).</summary>
    public Task<bool> SaveStaffAsync(int id, string name, string email, double rank, double allotment, bool isManager)
        => RunAsync(async () =>
        {
            var trimmedName = name.Trim();
            if (trimmedName.Length == 0)
            {
                ShowError("Enter a name.");
                return;
            }

            if (!TryGetWholeNumber(rank, 1, 100000, out var seniority))
            {
                ShowError("Enter a seniority rank of 1 or more.");
                return;
            }

            if (!TryGetWholeNumber(allotment, 0, 366, out var days))
            {
                ShowError("Enter 0 to 366 vacation days.");
                return;
            }

            var updated = await _session.Api.UpdateStaffAsync(id, new StaffUpdateRequest
            {
                Name = trimmedName,
                Email = email.Trim(),
                SeniorityRank = seniority,
                AllotmentDays = days,
                Role = isManager ? StaffRole.Manager : StaffRole.Staff,
            });

            ClearError();
            ShowStatus($"Saved {updated.Name}.");
            await ReloadAsync();
        });

    public Task<bool> RemoveStaffAsync(int id, string name) => RunAsync(async () =>
    {
        await _session.Api.DeleteStaffAsync(id);
        ClearError();
        ShowStatus($"Removed {name}.");
        await ReloadAsync();
    });

    private async Task ReloadAsync()
    {
        var staff = await _session.Api.GetStaffAsync();
        Replace(staff);

        JoinRequests.Clear();
        if (_session.IsManager)
        {
            foreach (var request in await _session.Api.GetJoinRequestsAsync())
            {
                JoinRequests.Add(JoinRequestItemViewModel.From(request));
            }
        }

        HasJoinRequests = JoinRequests.Count > 0;
    }

    private void Replace(IReadOnlyCollection<Staff> staff)
    {
        People.Clear();
        foreach (var s in staff.OrderBy(x => x.SeniorityRank))
        {
            People.Add(StaffItemViewModel.From(s));
        }

        // Suggest the next free rank for the add form.
        NewSeniorityRank = staff.Count == 0 ? 1 : staff.Max(x => x.SeniorityRank) + 1;
    }
}
