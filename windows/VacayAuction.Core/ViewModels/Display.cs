using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>Human-readable strings for enums and dates (keeps XAML free of converters).</summary>
public static class Display
{
    public static string RoleText(StaffRole role) => role == StaffRole.Manager ? "Manager" : "Staff";

    public static string Days(int count) => count == 1 ? "1 day" : $"{count} days";

}
