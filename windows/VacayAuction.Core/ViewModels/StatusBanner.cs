using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

public enum StatusTone
{
    Info,
    Success,
    Warning,
    Error,
}

public sealed record StatusBannerInfo(string Title, string Message, StatusTone Tone);

/// <summary>Pure functions that turn a RoundDetail into the banner texts.</summary>
public static class StatusBanner
{
    /// <summary>The staff-side "where am I" banner; null if the user is not in this round's queue.</summary>
    public static StatusBannerInfo? ForStaff(RoundDetail detail, int myId)
    {
        var queue = detail.Queue;
        var mine = queue.FirstOrDefault(e => e.Staff.Id == myId);
        if (mine is null)
        {
            return null;
        }

        var round = detail.Round;
        if (round.Status == RoundStatus.Draft)
        {
            return new("Not open yet", "Bidding for this round hasn't started.", StatusTone.Info);
        }

        var allotment = mine.Staff.AllotmentDays;
        var bid = mine.Bid;

        switch (mine.State)
        {
            case QueueState.Current:
                return new("You're up", $"Pick up to {Display.Days(allotment)} and submit your bid.", StatusTone.Success);

            case QueueState.Returned:
                return new(
                    "Returned: " + (string.IsNullOrWhiteSpace(bid?.Note) ? "(no note)" : bid!.Note),
                    "Your manager returned your bid. Adjust your days and submit again.",
                    StatusTone.Warning);

            case QueueState.PendingApproval:
                return new(
                    "Waiting on manager",
                    bid is null ? "Your bid is waiting for approval." : $"You requested {Display.Days(bid.Dates.Count)}: {Display.DateList(bid.Dates)}",
                    StatusTone.Info);

            case QueueState.Approved:
                return new(
                    "Approved",
                    bid is null ? "Your bid was approved." : Display.DateList(bid.Dates),
                    StatusTone.Success);

            case QueueState.Skipped:
                return new("Skipped", "Your turn was skipped. Contact your manager.", StatusTone.Error);

            default:
                if (round.Status == RoundStatus.Closed)
                {
                    return new("Round closed", "This round has finished.", StatusTone.Info);
                }

                // Everyone more senior who still has something outstanding.
                var ahead = queue
                    .TakeWhile(e => e.Staff.Id != myId)
                    .Count(e => e.State is QueueState.Waiting or QueueState.Current
                        or QueueState.PendingApproval or QueueState.Returned);
                return new($"{Display.People(ahead)} ahead of you", "You'll be able to pick days when it's your turn.", StatusTone.Info);
        }
    }

    /// <summary>One line describing who the round is waiting on.</summary>
    public static string Summary(RoundDetail detail)
    {
        var round = detail.Round;
        switch (round.Status)
        {
            case RoundStatus.Draft:
                return "Draft: open the round to start bidding.";
            case RoundStatus.Closed:
                return "Round closed.";
        }

        var current = detail.Queue.FirstOrDefault(e => e.Staff.Id == round.CurrentStaffId);
        if (current is null)
        {
            return "No one is up right now.";
        }

        var who = $"{current.Staff.Name} (#{current.Staff.SeniorityRank})";
        return current.State switch
        {
            QueueState.PendingApproval => $"{who} submitted a bid; waiting on manager approval.",
            QueueState.Returned => $"Returned to {who}; waiting for a new bid.",
            _ => $"Up now: {who}; waiting for their bid.",
        };
    }
}
