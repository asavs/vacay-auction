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
    public Bid? Bid { get; init; }
}

public sealed record CalendarDay
{
    public DateOnly Date { get; init; }
    public int Count { get; init; }
    public bool Full { get; init; }
}

public sealed record RoundDetail
{
    public Round Round { get; init; } = new();
    public IReadOnlyList<QueueEntry> Queue { get; init; } = Array.Empty<QueueEntry>();
    public IReadOnlyList<CalendarDay> Calendar { get; init; } = Array.Empty<CalendarDay>();
}

public sealed record ApiError
{
    public string? Error { get; init; }
}

// Request bodies.

public sealed record CreateStaffRequest(
    string Name,
    string Email,
    int SeniorityRank,
    int AllotmentDays,
    StaffRole Role);

public sealed record CreateRoundRequest(string Name, int Year, int MaxOffPerDay);

public sealed record SubmitBidRequest(IReadOnlyList<DateOnly> Dates);

public sealed record ReturnBidRequest(string Note);
