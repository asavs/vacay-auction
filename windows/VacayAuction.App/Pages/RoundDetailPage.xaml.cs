using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

public sealed partial class RoundDetailPage : Page
{
    private static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(5);

    private DispatcherQueueTimer? _timer;
    private CalendarView? _calendar;
    private string _calendarKey = "";
    private bool _suppressSelectionEvents;

    public RoundDetailPage()
    {
        InitializeComponent();
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
    }

    public RoundDetailViewModel ViewModel { get; } = new RoundDetailViewModel(AppServices.Session);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);

        if (e.Parameter is int roundId)
        {
            ViewModel.SetRound(roundId);
        }

        ViewModel.DetailUpdated -= OnDetailUpdated;
        ViewModel.DetailUpdated += OnDetailUpdated;
        StartPolling();
        await ViewModel.RefreshAsync();
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        TearDown();
    }

    // The outer frame navigating away (Switch user) does not call OnNavigatedFrom on
    // pages inside the shell's frame, so also stop on Unloaded.
    private void OnUnloaded(object sender, RoutedEventArgs e) => TearDown();

    // Defensive: if the page is re-added to the tree after an Unloaded, resume.
    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_timer is null && ViewModel.RoundId != 0)
        {
            ViewModel.DetailUpdated -= OnDetailUpdated;
            ViewModel.DetailUpdated += OnDetailUpdated;
            StartPolling();
        }
    }

    private void TearDown()
    {
        StopPolling();
        ViewModel.DetailUpdated -= OnDetailUpdated;
    }

    // ---- Polling -----------------------------------------------------------

    private void StartPolling()
    {
        StopPolling();
        _timer = DispatcherQueue.CreateTimer();
        _timer.Interval = PollInterval;
        _timer.IsRepeating = true;
        _timer.Tick += OnTimerTick;
        _timer.Start();
    }

    private void StopPolling()
    {
        if (_timer is not null)
        {
            _timer.Stop();
            _timer.Tick -= OnTimerTick;
            _timer = null;
        }
    }

    private async void OnTimerTick(DispatcherQueueTimer sender, object args)
    {
        await ViewModel.RefreshAsync(silent: true);
    }

    // ---- Buttons -----------------------------------------------------------

    private async void OnRefreshClick(object sender, RoutedEventArgs e) => await ViewModel.RefreshAsync();

    private async void OnOpenClick(object sender, RoutedEventArgs e) => await ViewModel.OpenAsync();

    private async void OnApproveClick(object sender, RoutedEventArgs e) => await ViewModel.ApproveAsync();

    private async void OnReturnClick(object sender, RoutedEventArgs e) => await ViewModel.ReturnAsync();

    private async void OnSubmitClick(object sender, RoutedEventArgs e) => await ViewModel.SubmitAsync();

    private async void OnSkipClick(object sender, RoutedEventArgs e)
    {
        var who = string.IsNullOrEmpty(ViewModel.CurrentPersonName) ? "the current person" : ViewModel.CurrentPersonName;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Skip current person?",
            Content = $"Skip {who}? They lose their turn this round and the next person in seniority order is up.",
            PrimaryButtonText = "Skip",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };

        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            await ViewModel.SkipAsync();
        }
    }

    // ---- View-model -> view sync -------------------------------------------

    private void OnDetailUpdated(object? sender, EventArgs e)
    {
        MyStatusBar.Severity = ViewModel.MyStatusTone switch
        {
            StatusTone.Success => InfoBarSeverity.Success,
            StatusTone.Warning => InfoBarSeverity.Warning,
            StatusTone.Error => InfoBarSeverity.Error,
            _ => InfoBarSeverity.Informational,
        };

        SyncCalendar();
    }

    /// <summary>
    /// (Re)creates the CalendarView when the picker becomes visible or the set of full
    /// days changes. CalendarView only raises CalendarViewDayItemChanging for newly
    /// realized cells, so rebuilding is the simplest way to refresh black-out days.
    /// </summary>
    private void SyncCalendar()
    {
        if (!ViewModel.CanPick)
        {
            RemoveCalendar();
            return;
        }

        if (_calendar is not null && _calendarKey == ViewModel.CalendarKey)
        {
            return;
        }

        RemoveCalendar();

        var year = ViewModel.Year;
        var calendar = new CalendarView
        {
            SelectionMode = CalendarViewSelectionMode.Multiple,
            MinDate = ToOffset(new DateOnly(year, 1, 1)),
            MaxDate = ToOffset(new DateOnly(year, 12, 31)),
            IsTodayHighlighted = false,
        };
        calendar.CalendarViewDayItemChanging += OnCalendarDayItemChanging;

        _suppressSelectionEvents = true;
        foreach (var date in ViewModel.SelectedDates)
        {
            calendar.SelectedDates.Add(ToOffset(date));
        }
        _suppressSelectionEvents = false;

        calendar.SelectedDatesChanged += OnCalendarSelectedDatesChanged;

        var firstDate = ViewModel.SelectedDates.Count > 0
            ? ViewModel.SelectedDates.Min()
            : new DateOnly(year, 1, 1);
        calendar.Loaded += (_, _) => calendar.SetDisplayDate(ToOffset(firstDate));

        _calendar = calendar;
        _calendarKey = ViewModel.CalendarKey;
        CalendarHost.Child = calendar;
    }

    private void RemoveCalendar()
    {
        if (_calendar is not null)
        {
            _calendar.SelectedDatesChanged -= OnCalendarSelectedDatesChanged;
            _calendar.CalendarViewDayItemChanging -= OnCalendarDayItemChanging;
            _calendar = null;
        }

        _calendarKey = "";
        CalendarHost.Child = null;
    }

    private void OnCalendarDayItemChanging(CalendarView sender, CalendarViewDayItemChangingEventArgs args)
    {
        // Full days can't be selected.
        args.Item.IsBlackout = ViewModel.IsFullDay(ToDateOnly(args.Item.Date));
    }

    private void OnCalendarSelectedDatesChanged(CalendarView sender, CalendarViewSelectedDatesChangedEventArgs args)
    {
        if (_suppressSelectionEvents)
        {
            return;
        }

        foreach (var removed in args.RemovedDates)
        {
            ViewModel.RemoveDate(ToDateOnly(removed));
        }

        var rejected = new List<DateTimeOffset>();
        foreach (var added in args.AddedDates)
        {
            if (!ViewModel.TryAddDate(ToDateOnly(added)))
            {
                rejected.Add(added);
            }
        }

        if (rejected.Count > 0)
        {
            // Undo over-allotment picks after this event finishes (don't mutate
            // SelectedDates from inside its own change notification).
            DispatcherQueue.TryEnqueue(() =>
            {
                _suppressSelectionEvents = true;
                foreach (var date in rejected)
                {
                    sender.SelectedDates.Remove(date);
                }
                _suppressSelectionEvents = false;
            });
        }
    }

    // CalendarView works in DateTimeOffset; we treat every value as a local calendar date.
    private static DateTimeOffset ToOffset(DateOnly date) =>
        new DateTimeOffset(date.ToDateTime(TimeOnly.MinValue, DateTimeKind.Local));

    private static DateOnly ToDateOnly(DateTimeOffset value) =>
        DateOnly.FromDateTime(value.LocalDateTime);
}
