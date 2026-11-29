using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Staff list + add staff (manager).</summary>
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

    public StaffListViewModel(Session session)
    {
        _session = session;
    }

    public bool IsManager => _session.IsManager;

    public ObservableCollection<StaffItemViewModel> People { get; } = new();

    public Task LoadAsync() => RunAsync(async () =>
    {
        var staff = await _session.Api.GetStaffAsync();
        Replace(staff);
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
            ShowError("Seniority rank must be 1 or more (1 = most senior).");
            return;
        }

        if (!TryGetWholeNumber(NewAllotmentDays, 0, 366, out var allotment))
        {
            ShowError("Allotment must be between 0 and 366 days.");
            return;
        }

        var role = NewIsManager ? StaffRole.Manager : StaffRole.Staff;
        await _session.Api.CreateStaffAsync(new CreateStaffRequest(name, email, rank, allotment, role));

        NewName = "";
        NewEmail = "";
        NewIsManager = false;
        ClearError();

        var staff = await _session.Api.GetStaffAsync();
        Replace(staff);
    });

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
