using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

// Immutable rows for list templates. Only string/bool properties so XAML can
// x:Bind them without converters. Records give value equality, which the
// screens use to skip rebuilding a list when a poll returns identical data.

public sealed record StaffItemViewModel(int Id, string Name, string Detail)
{
    public static StaffItemViewModel From(Staff s) => new(
        s.Id,
        s.Name,
        $"#{s.SeniorityRank} · {Display.RoleText(s.Role)} · {Display.Days(s.AllotmentDays)} · {s.Email}");
}

public sealed record RoundItemViewModel(int Id, string Name, string Detail)
{
    public static RoundItemViewModel From(Round r) => new(
        r.Id,
        r.Name,
        $"{r.Year} · {Display.RoundStatusText(r.Status)} · max {r.MaxOffPerDay} off per day");
}

public sealed record QueueItemViewModel(
    int StaffId,
    string RankText,
    string Name,
    string StateText,
    string DatesText,
    bool HasDates,
    string NoteText,
    bool HasNote,
    bool IsCurrent,
    bool IsMe)
{
    public static QueueItemViewModel From(QueueEntry entry, int? currentStaffId, int myId)
    {
        var bid = entry.Bid;
        var dates = bid is null || bid.Dates.Count == 0
            ? ""
            : $"{Display.Days(bid.Dates.Count)}: {Display.CompactDateList(bid.Dates, 6)}";
        var note = bid?.Note;
        var hasNote = !string.IsNullOrWhiteSpace(note);

        return new QueueItemViewModel(
            StaffId: entry.Staff.Id,
            RankText: "#" + entry.Staff.SeniorityRank,
            Name: entry.Staff.Name,
            StateText: $"{Display.QueueStateText(entry.State)} · {Display.Days(entry.Staff.AllotmentDays)} allotted",
            DatesText: dates,
            HasDates: dates.Length > 0,
            NoteText: hasNote ? "Note: " + note : "",
            HasNote: hasNote,
            IsCurrent: currentStaffId == entry.Staff.Id,
            IsMe: entry.Staff.Id == myId);
    }
}
