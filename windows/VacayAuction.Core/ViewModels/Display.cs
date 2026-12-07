using System.Globalization;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Human-readable strings for enums and dates (keeps XAML free of converters).</summary>
public static class Display
{
    public static string RoleText(StaffRole role) => role == StaffRole.Manager ? "Manager" : "Staff";

    public static string Days(int count) => count == 1 ? "1 day" : $"{count} days";

    /// <summary>An RFC 3339 UTC timestamp as the user's local "Dec 7, 2:25 AM".</summary>
    public static string Timestamp(string iso)
    {
        if (DateTimeOffset.TryParse(iso, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var at))
        {
            return at.LocalDateTime.ToString("MMM d, h:mm tt", CultureInfo.CurrentCulture);
        }

        return iso;
    }
}
