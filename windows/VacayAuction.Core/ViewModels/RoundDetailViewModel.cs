using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.ViewModels;

/// <summary>
/// One round: seniority queue, manager actions (open / approve / return / skip)
/// and, when it's the signed-in user's turn, the day picker state.
/// The page owns the CalendarView and polling timer; this class owns the rules.
/// </summary>
public sealed partial class RoundDetailViewModel : ViewModelBase
{
    private readonly Session _session;
    private readonly HashSet<DateOnly> _selected = new();
    private HashSet<DateOnly> _fullDays = new();
    private int? _pendingBidId;
    private int? _seededFromBidId;
    private bool _refreshing;

    [ObservableProperty]
    private string title = "Round";

    [ObservableProperty]
    private string subtitle = "";

    [ObservableProperty]
    private string summary = "";

    [ObservableProperty]
    private string lastUpdated = "";

    // ---- Manager ----

    [ObservableProperty]
    private bool canOpen;

    [ObservableProperty]
    private bool canSkip;

    [ObservableProperty]
    private bool hasPendingBid;

    [ObservableProperty]
    private bool hasNoPendingBid = true;

    [ObservableProperty]
    private string pendingBidHeader = "";

    [ObservableProperty]
    private string pendingBidDates = "";

    [ObservableProperty]
    private string returnNote = "";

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
    private StatusTone myStatusTone;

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

    public Task ApproveAsync() => RunAsync(async () =>
    {
        if (_pendingBidId is not int bidId)
        {
            ShowError("There is no bid waiting for approval.");
            return;
        }

        Apply(await _session.Api.ApproveBidAsync(bidId));
    });

    public Task ReturnAsync() => RunAsync(async () =>
    {
        if (_pendingBidId is not int bidId)
        {
            ShowError("There is no bid waiting for approval.");
            return;
        }

        var note = ReturnNote.Trim();
        if (note.Length == 0)
        {
            ShowError("Add a note explaining why the bid is being returned.");
            return;
        }

        Apply(await _session.Api.ReturnBidAsync(bidId, note));
        ReturnNote = "";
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
            SelectionCounter += " (limit reached)";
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
        var me = _session.CurrentUser;
        if (me is null)
        {
            return; // Signed out while a request was in flight.
        }

        Detail = detail;
        var round = detail.Round;

        Title = round.Name;
        Subtitle = $"{round.Year} · {Display.RoundStatusText(round.Status)} · max {round.MaxOffPerDay} off per day";
        Summary = StatusBanner.Summary(detail);

        // Queue (rebuild only when something changed, so polling doesn't flicker).
        var items = detail.Queue
            .Select(e => QueueItemViewModel.From(e, round.CurrentStaffId, me.Id))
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

        // Manager panel.
        var current = detail.Queue.FirstOrDefault(e => e.Staff.Id == round.CurrentStaffId);
        CurrentPersonName = current?.Staff.Name ?? "";
        CanOpen = IsManager && round.Status == RoundStatus.Draft;
        CanSkip = IsManager && round.Status == RoundStatus.Open && round.CurrentStaffId is not null;

        var pending = detail.Queue.FirstOrDefault(e => e.State == QueueState.PendingApproval && e.Bid is not null);
        _pendingBidId = pending?.Bid?.Id;
        HasPendingBid = IsManager && pending is not null;
        HasNoPendingBid = !HasPendingBid;
        if (pending?.Bid is Bid pendingBid)
        {
            PendingBidHeader = $"{pending.Staff.Name} (#{pending.Staff.SeniorityRank}) requested "
                + $"{pendingBid.Dates.Count} of {pending.Staff.AllotmentDays} days";
            PendingBidDates = Display.DateList(pendingBid.Dates);
        }
        else
        {
            PendingBidHeader = "";
            PendingBidDates = "";
        }

        // Signed-in user's own banner.
        var banner = StatusBanner.ForStaff(detail, me.Id);
        HasMyStatus = banner is not null;
        MyStatusTitle = banner?.Title ?? "";
        MyStatusMessage = banner?.Message ?? "";
        MyStatusTone = banner?.Tone ?? StatusTone.Info;

        // Picker: it's my turn and I have no bid awaiting a decision.
        var mine = detail.Queue.FirstOrDefault(e => e.Staff.Id == me.Id);
        Allotment = mine?.Staff.AllotmentDays ?? me.AllotmentDays;
        var wasPicking = CanPick;
        var canPickNow = round.Status == RoundStatus.Open
            && round.CurrentStaffId == me.Id
            && mine is not null
            && mine.State is QueueState.Current or QueueState.Returned;

        if (!canPickNow)
        {
            _selected.Clear();
        }
        else
        {
            if (!wasPicking)
            {
                _selected.Clear();
            }

            // After a return, start from the previously requested days.
            if (mine!.Bid is Bid previous
                && previous.Status == BidStatus.Returned
                && _seededFromBidId != previous.Id)
            {
                _seededFromBidId = previous.Id;
                _selected.Clear();
                foreach (var d in previous.Dates.Take(Allotment))
                {
                    _selected.Add(d);
                }
            }

            _selected.RemoveWhere(d => _fullDays.Contains(d) || d.Year != round.Year);
        }

        CalendarKey = string.Create(
            CultureInfo.InvariantCulture,
            $"{round.Id}:{round.Year}:{string.Join(",", _fullDays.OrderBy(d => d).Select(d => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)))}");
        CanPick = canPickNow;
        UpdateSelectionState();

        LastUpdated = "Updated " + DateTime.Now.ToString("T", CultureInfo.CurrentCulture);
        DetailUpdated?.Invoke(this, EventArgs.Empty);
    }

    private void UpdateSelectionState()
    {
        SelectionCounter = $"{_selected.Count} of {Allotment} days selected";
        CanSubmit = CanPick && _selected.Count > 0 && _selected.Count <= Allotment;
    }
}
