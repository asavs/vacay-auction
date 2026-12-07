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

/// <summary>One row of "Waiting for you" (a pending join request).</summary>
public sealed record JoinRequestItemViewModel(int Id, string Name, string Detail)
{
    public static JoinRequestItemViewModel From(JoinRequest r) => new(
        r.Id,
        r.Name,
        string.IsNullOrWhiteSpace(r.Email) ? "Asked to join" : r.Email);
}

/// <summary>One row of the activity log.</summary>
public sealed record ActivityItemViewModel(int Id, string Summary, string Time);

public sealed record QueueItemViewModel(string RankText, string Name, string StateText, string Detail, bool IsMe);

public sealed record ReviewItemViewModel(int BidId, string Title, string StaffName, string Dates);
