using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>
/// One round: seniority queue, manager actions (open / approve / return / skip)
/// and, when it's the signed-in user's turn, the day picker state.
/// The page owns the CalendarView and polling timer; Rust supplies the wording and available actions.
/// </summary>
public sealed partial class RoundDetailViewModel : ViewModelBase
{
    private readonly Session _session;
    private readonly HashSet<DateOnly> _selected = new();
    private HashSet<DateOnly> _fullDays = new();
    private IReadOnlyList<DateOnly> _prefill = Array.Empty<DateOnly>();
    private bool _refreshing;

    [ObservableProperty]
    private string title = "Round";

    [ObservableProperty]
    private string roundStatus = "";

    [ObservableProperty]
    private string summary = "";

    // ---- Manager ----

    [ObservableProperty]
    private bool canOpen;

    [ObservableProperty]
    private bool canSkip;

    [ObservableProperty]
    private string managerHeading = "";

    [ObservableProperty]
    private string rules = "";

    [ObservableProperty]
    private string ownDates = "";

    [ObservableProperty]
    private bool hasPendingDates;

    [ObservableProperty]
    private bool hasDateLines;

    [ObservableProperty]
    private bool hasApprovedDates;

    [ObservableProperty]
    private string ownDatesHeading = "Your dates";

    [ObservableProperty]
    private bool canWithdraw;

    [ObservableProperty]
    private string submitLabel = "Submit bid";

    public ObservableCollection<ReviewItemViewModel> Reviews { get; } = new();

    [ObservableProperty]
    private string currentPersonName = "";

    // ---- Signed-in user's own status / picker ----

    [ObservableProperty]
    private bool hasMyStatus;

    [ObservableProperty]
    private string myStatusTitle = "";

    [ObservableProperty]
    private string myStatusMessage = "";

    [ObservableProperty]
    private string myStatusTone = "";

    [ObservableProperty]
    private bool canPick;

    [ObservableProperty]
    private string selectionCounter = "";

    [ObservableProperty]
    private bool canSubmit;

    public RoundDetailViewModel(Session session)
    {
        _session = session;
    }

    /// <summary>Raised after every successful load so the page can sync the CalendarView.</summary>
    public event EventHandler? DetailUpdated;

    public int RoundId { get; private set; }

    public Uri ArtworkUri => new(_session.Api.BaseUri, "art/lake.jpg");

    public bool IsManager => _session.IsManager;

    public RoundDetail? Detail { get; private set; }

    public ObservableCollection<QueueItemViewModel> Queue { get; } = new();

    /// <summary>The round's year (picker range is Jan 1 - Dec 31 of it).</summary>
    public int Year => Detail?.Round.Year ?? DateTime.Today.Year;

    /// <summary>The signed-in user's allotment for this round.</summary>
    public int Allotment { get; private set; }

    public IReadOnlyCollection<DateOnly> SelectedDates => _selected;

    /// <summary>Changes whenever the picker's black-out days or range change; the page rebuilds the CalendarView then.</summary>
    public string CalendarKey { get; private set; } = "";

    public bool IsFullDay(DateOnly date) => _fullDays.Contains(date);

    public void SetRound(int roundId)
    {
        RoundId = roundId;
    }

    // ---- Loading ----------------------------------------------------------

    /// <param name="silent">Polling: no busy indicator.</param>
    public async Task RefreshAsync(bool silent = false)
    {
        if (_refreshing || RoundId == 0 || _session.CurrentUser is null)
        {
            return;
        }

        _refreshing = true;
        try
        {
            await RunAsync(async () => Apply(await _session.Api.GetRoundAsync(RoundId)), showBusy: !silent);
        }
        finally
        {
            _refreshing = false;
        }
    }

    // ---- Manager actions --------------------------------------------------

    public Task OpenAsync() => RunAsync(async () =>
        Apply(await _session.Api.OpenRoundAsync(RoundId)));

    public Task ApproveAsync(int bidId) => RunAsync(async () =>
        Apply(await _session.Api.ApproveBidAsync(bidId)));

    public Task ReturnAsync(int bidId, string note) => RunAsync(async () =>
        Apply(await _session.Api.ReturnBidAsync(bidId, note)));

    public Task WithdrawAsync() => RunAsync(async () =>
    {
        if (Detail?.Viewer.PendingBidId is int bidId)
        {
            Apply(await _session.Api.WithdrawBidAsync(bidId));
        }
    });

    public Task SkipAsync() => RunAsync(async () =>
        Apply(await _session.Api.SkipCurrentAsync(RoundId)));

    // ---- Picker -----------------------------------------------------------

    /// <summary>Called when the user selects a day. Returns false if the selection must be undone.</summary>
    public bool TryAddDate(DateOnly date)
    {
        if (_selected.Contains(date))
        {
            return true;
        }

        if (!CanPick || date.Year != Year || IsFullDay(date))
        {
            return false;
        }

        if (_selected.Count >= Allotment)
        {
            UpdateSelectionState();
            return false;
        }

        _selected.Add(date);
        UpdateSelectionState();
        return true;
    }

    public void RemoveDate(DateOnly date)
    {
        if (_selected.Remove(date))
        {
            UpdateSelectionState();
        }
    }

    public Task SubmitAsync() => RunAsync(async () =>
    {
        if (!CanPick)
        {
            ShowError("It isn't your turn.");
            return;
        }

        if (_selected.Count == 0 || _selected.Count > Allotment)
        {
            ShowError($"Pick between 1 and {Allotment} days.");
            return;
        }

        var dates = _selected.OrderBy(d => d).ToList();
        await _session.Api.SubmitBidAsync(RoundId, dates);
        _selected.Clear();
        ClearError();

        // POST .../bids returns only the Bid, so re-fetch the round.
        Apply(await _session.Api.GetRoundAsync(RoundId));
    });

    // ---- State ------------------------------------------------------------

    private void Apply(RoundDetail detail)
    {
        if (_session.CurrentUser is null)
        {
            return; // Signed out while a request was in flight.
        }

        Detail = detail;
        var round = detail.Round;

        Title = round.Name;
        RoundStatus = detail.TurnLabel ?? round.StatusLabel;
        Rules = string.Join("\n", round.Rules);

        // Queue (rebuild only when something changed, so polling doesn't flicker).
        var items = detail.Queue
            .Select((e, i) => new QueueItemViewModel($"{i + 1}.", e.Staff.Name, e.StateLabel, e.Detail, e.IsYou))
            .ToList();
        if (!items.SequenceEqual(Queue))
        {
            Queue.Clear();
            foreach (var item in items)
            {
                Queue.Add(item);
            }
        }

        _fullDays = detail.Calendar.Where(c => c.Full).Select(c => c.Date).ToHashSet();

        var manager = detail.Manager;
        Summary = manager?.Message ?? "";
        ManagerHeading = manager?.Heading ?? "Bidding status";
        CanOpen = manager?.CanOpen == true;
        CurrentPersonName = manager?.SkipStaffName ?? "";
        CanSkip = manager?.SkipStaffName is not null;
        var reviews = manager?.Reviews?.Select(r =>
            new ReviewItemViewModel(r.BidId, r.Title, r.StaffName, string.Join("\n", r.DateRanges))).ToList() ?? new();
        if (!reviews.SequenceEqual(Reviews))
        {
            Reviews.Clear();
            foreach (var review in reviews)
            {
                Reviews.Add(review);
            }
        }

        var viewer = detail.Viewer;
        MyStatusTitle = viewer.Banner?.Title ?? "";
        MyStatusMessage = viewer.Banner?.Body ?? "";
        MyStatusTone = viewer.Banner?.Tone ?? "";
        CanWithdraw = viewer.PendingBidId.HasValue;
        HasApprovedDates = !viewer.CanBid && !CanWithdraw && viewer.ApprovedRanges.Count > 0;
        var approval = viewer.Banner is { Kind: "approved" } or { Kind: null, Title: "Your vacation is approved" }
            ? viewer.Banner : null;
        HasMyStatus = viewer.Banner is not null && !viewer.CanBid && !(HasApprovedDates && approval is not null);
        HasPendingDates = !HasApprovedDates && viewer.PendingRanges.Count > 0;
        if (HasApprovedDates && approval is { Title: not "Your vacation is approved" })
        {
            OwnDatesHeading = approval.Title;
            OwnDates = approval.Body ?? "";
        }
        else if (HasApprovedDates && viewer.ApprovedDates.Count == 1)
        {
            OwnDatesHeading = $"You’re off {viewer.ApprovedDates[0].ToString("dddd, MMMM d", CultureInfo.InvariantCulture)}.";
            OwnDates = "";
        }
        else
        {
            OwnDatesHeading = HasApprovedDates ? "Your days off" : "Your requested days";
            OwnDates = string.Join("\n", HasApprovedDates ? viewer.ApprovedRanges : viewer.PendingRanges);
        }
        HasDateLines = OwnDates.Length > 0;
        SubmitLabel = viewer.SubmitLabel;
        Allotment = viewer.AllotmentDays;

        if (!viewer.CanBid || !CanPick || !_prefill.SequenceEqual(viewer.PrefillDates))
        {
            _selected.Clear();
            if (viewer.CanBid)
            {
                _selected.UnionWith(viewer.PrefillDates);
            }
        }
        _prefill = viewer.PrefillDates;
        _selected.ExceptWith(_fullDays);

        CalendarKey = string.Create(
            CultureInfo.InvariantCulture,
            $"{round.Id}:{round.Year}:{string.Join(",", _prefill)}:{string.Join(",", _fullDays.OrderBy(d => d).Select(d => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)))}");
        CanPick = viewer.CanBid;
        UpdateSelectionState();

        DetailUpdated?.Invoke(this, EventArgs.Empty);
    }

    private void UpdateSelectionState()
    {
        SelectionCounter = $"{_selected.Count} of {Allotment} selected";
        CanSubmit = CanPick && _selected.Count > 0 && _selected.Count <= Allotment;
    }
}
