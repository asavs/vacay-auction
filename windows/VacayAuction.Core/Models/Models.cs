using System.Text.Json.Serialization;

namespace VacayAuction.Core.Models;

// Wire types for the Rust backend. JSON is snake_case; the naming policy in
// ApiClient.JsonOptions maps e.g. SeniorityRank <-> "seniority_rank" and
// QueueState.PendingApproval <-> "pending_approval". Dates are "YYYY-MM-DD",
// which System.Text.Json reads/writes natively for DateOnly in .NET 8.

public enum StaffRole
{
    Staff,
    Manager,
}

public enum RoundStatus
{
    Draft,
    Open,
    Closed,
}

public enum BidStatus
{
    Pending,
    Approved,
    Returned,
    Skipped,
}

public enum QueueState
{
    Waiting,
    Current,
    PendingApproval,
    Returned,
    Approved,
    Skipped,
}

public sealed record Staff
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
    public string Email { get; init; } = "";
    public int SeniorityRank { get; init; }
    public int AllotmentDays { get; init; }
    public StaffRole Role { get; init; }

    [JsonIgnore]
    public bool IsManager => Role == StaffRole.Manager;
}

public sealed record VacationYear(int Id, int Year);
public sealed record YearHome(IReadOnlyList<VacationYear> Years, int? HomeId, int? NextYear);

public sealed record Round
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
    public int Year { get; init; }
    public RoundStatus Status { get; init; }
    public string StatusLabel { get; init; } = "";
    public string Summary { get; init; } = "";
    public IReadOnlyList<string> Rules { get; init; } = Array.Empty<string>();
    public int MaxOffPerDay { get; init; }
    public int? CurrentStaffId { get; init; }
}

public sealed record Bid
{
    public int Id { get; init; }
    public int RoundId { get; init; }
    public int StaffId { get; init; }
    public IReadOnlyList<DateOnly> Dates { get; init; } = Array.Empty<DateOnly>();
    public BidStatus Status { get; init; }
    public string? Note { get; init; }
    public string? SubmittedAt { get; init; }
    public string? DecidedAt { get; init; }
}

public sealed record QueueEntry
{
    public Staff Staff { get; init; } = new();
    public QueueState State { get; init; }
    public string StateLabel { get; init; } = "";
    public string Detail { get; init; } = "";
    public bool IsYou { get; init; }
    public Bid? Bid { get; init; }
}

public sealed record CalendarDay
{
    public DateOnly Date { get; init; }
    public int Count { get; init; }
    public bool Full { get; init; }
    public int Limit { get; init; }
    public bool Blocked { get; init; }
    public IReadOnlyList<string> Names { get; init; } = Array.Empty<string>();
}

public sealed record Banner(string Title, string? Body, string Tone)
{
    public string? Kind { get; init; }
}
public sealed record Review(int BidId, string Title, IReadOnlyList<string> DateRanges)
{
    public string StaffName { get; init; } = "";
    public IReadOnlyList<DateOnly> Dates { get; init; } = Array.Empty<DateOnly>();
}
public sealed record ManagerPanel(string? Heading, string? Message, bool CanOpen, string? SkipStaffName,
    IReadOnlyList<Review> Reviews);

public sealed record Viewer
{
    public bool ShowRulesOnEntry { get; init; }
    public Banner? Banner { get; init; }
    public bool CanBid { get; init; }
    public string SubmitLabel { get; init; } = "Submit bid";
    public int AllotmentDays { get; init; }
    public IReadOnlyList<DateOnly> PrefillDates { get; init; } = Array.Empty<DateOnly>();
    public int? PendingBidId { get; init; }
    public IReadOnlyList<string> PendingRanges { get; init; } = Array.Empty<string>();
    public IReadOnlyList<DateOnly> ApprovedDates { get; init; } = Array.Empty<DateOnly>();
    public IReadOnlyList<string> ApprovedRanges { get; init; } = Array.Empty<string>();
}

public sealed record RoundDetail
{
    public string? TurnLabel { get; init; }
    public Viewer Viewer { get; init; } = new();
    public ManagerPanel? Manager { get; init; }
    public Round Round { get; init; } = new();
    public IReadOnlyList<QueueEntry> Queue { get; init; } = Array.Empty<QueueEntry>();
    public IReadOnlyList<CalendarDay> Calendar { get; init; } = Array.Empty<CalendarDay>();
}

public sealed record ApiError
{
    public string? Error { get; init; }
}

/// <summary>Someone waiting for the manager to approve their request to join.</summary>
public sealed record JoinRequest(int Id, string Name, string Email);

/// <summary>One line in the manager's activity log, newest first.</summary>
public sealed record ActivityEvent
{
    public int Id { get; init; }
    /// <summary>RFC 3339 UTC timestamp.</summary>
    public string At { get; init; } = "";
    public int? ActorId { get; init; }
    public string ActorName { get; init; } = "";
    public string Action { get; init; } = "";
    public string Summary { get; init; } = "";
    public int? RoundId { get; init; }
}

// Request bodies.

public sealed record CreateStaffRequest(
    string Name,
    string Email,
    int SeniorityRank,
    int AllotmentDays,
    StaffRole Role);

/// <summary>Ask to be added to the list (no sign-in needed).</summary>
public sealed record JoinRequestRequest(string Name, string Email);

/// <summary>Changes to a person; null fields stay as they are on the server.</summary>
public sealed record StaffUpdateRequest
{
    public string? Name { get; init; }
    public string? Email { get; init; }
    public int? SeniorityRank { get; init; }
    public int? AllotmentDays { get; init; }
    public StaffRole? Role { get; init; }
}

/// <summary>Set the manager's passcode, or clear it with null.</summary>
public sealed record PasscodeRequest(string? Passcode);

public sealed record CreateRoundRequest(string Name, int Year, int MaxOffPerDay);

public sealed record SubmitBidRequest(IReadOnlyList<DateOnly> Dates);

public sealed record ReturnBidRequest(string Note);
