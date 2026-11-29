using System.Globalization;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Human-readable strings for enums and dates (keeps XAML free of converters).</summary>
public static class Display
{
    public static string RoleText(StaffRole role) => role == StaffRole.Manager ? "Manager" : "Staff";

    public static string RoundStatusText(RoundStatus status) => status switch
    {
        Models.RoundStatus.Draft => "Draft",
        Models.RoundStatus.Open => "Open",
        Models.RoundStatus.Closed => "Closed",
        _ => status.ToString(),
    };

    public static string QueueStateText(QueueState state) => state switch
    {
        Models.QueueState.Waiting => "Waiting",
        Models.QueueState.Current => "Up now",
        Models.QueueState.PendingApproval => "Pending approval",
        Models.QueueState.Returned => "Returned",
        Models.QueueState.Approved => "Approved",
        Models.QueueState.Skipped => "Skipped",
        _ => state.ToString(),
    };

    public static string Days(int count) => count == 1 ? "1 day" : $"{count} days";

    public static string People(int count) => count == 1 ? "1 person" : $"{count} people";

    /// <summary>"Mon Jun 3, Tue Jun 4, ..." in date order.</summary>
    public static string DateList(IEnumerable<DateOnly> dates) =>
        string.Join(", ", dates.OrderBy(d => d).Select(d => d.ToString("ddd MMM d", CultureInfo.CurrentCulture)));

    /// <summary>"Jun 3, Jun 4, Jun 5 (+4 more)".</summary>
    public static string CompactDateList(IEnumerable<DateOnly> dates, int max)
    {
        var ordered = dates.OrderBy(d => d).ToList();
        var shown = string.Join(", ", ordered.Take(max).Select(d => d.ToString("MMM d", CultureInfo.CurrentCulture)));
        return ordered.Count > max ? $"{shown} (+{ordered.Count - max} more)" : shown;
    }
}
