using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

// Immutable rows for list templates. Only string/bool properties so XAML can
// x:Bind them without converters. Records give value equality, which the
// screens use to skip rebuilding a list when a poll returns identical data.

public sealed record StaffItemViewModel(int Id, string Name, string Detail, string ProfileDetail)
{
    public static StaffItemViewModel From(Staff s) => new(
        s.Id,
        s.Name,
        s.IsManager ? $"Manager · {s.Email}" : $"Rank {s.SeniorityRank} · {Display.Days(s.AllotmentDays)} · {s.Email}",
        s.IsManager ? "Manager" : $"Rank {s.SeniorityRank}");
}

public sealed record QueueItemViewModel(string RankText, string Name, string StateText, string Detail, bool IsMe);

public sealed record ReviewItemViewModel(int BidId, string Title, string StaffName, string Dates);
