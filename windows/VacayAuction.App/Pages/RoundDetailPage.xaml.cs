using Microsoft.UI.Dispatching;
using VacayAuction.Core.Models;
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
    private bool _rulesPrompted;
    private bool _rulesOpen;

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
        _ = PromptForRulesAsync();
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

    private async void OnPullToRefresh(RefreshContainer sender, RefreshRequestedEventArgs args)
    {
        var deferral = args.GetDeferral();
        try { await ViewModel.RefreshAsync(silent: true); }
        finally { deferral.Complete(); }
    }

    private async void OnOpenClick(object sender, RoutedEventArgs e)
    {
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Open bidding?",
            Content = "The first person’s turn starts now. Year settings will be locked.",
            PrimaryButtonText = "Open bidding",
            CloseButtonText = "Cancel",
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary) await ViewModel.OpenAsync();
    }

    private async void OnApproveClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button { DataContext: ReviewItemViewModel review }) await ViewModel.ApproveAsync(review.BidId);
    }

    private async void OnWithdrawClick(object sender, RoutedEventArgs e) => await ViewModel.WithdrawAsync();

    private async void OnReturnClick(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { DataContext: ReviewItemViewModel review }) return;
        var note = new TextBox { Header = "What needs to change?", AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap };
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Request changes",
            Content = new StackPanel
            {
                Spacing = 8,
                Children =
                {
                    new TextBlock { Text = review.StaffName, TextWrapping = TextWrapping.Wrap },
                    new TextBlock { Text = review.Dates, TextWrapping = TextWrapping.Wrap },
                    note,
                },
            },
            PrimaryButtonText = "Send",
            CloseButtonText = "Cancel",
            IsPrimaryButtonEnabled = false,
        };
        note.TextChanged += (_, _) => dialog.IsPrimaryButtonEnabled = !string.IsNullOrWhiteSpace(note.Text);
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            await ViewModel.ReturnAsync(review.BidId, note.Text.Trim());
        }
    }

    private async void OnSubmitClick(object sender, RoutedEventArgs e) => await ViewModel.SubmitAsync();

    private async void OnSkipClick(object sender, RoutedEventArgs e)
    {
        var who = string.IsNullOrEmpty(ViewModel.CurrentPersonName) ? "the current person" : ViewModel.CurrentPersonName;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = $"Skip {who}?",
            Content = "This ends their turn. They can still bid on available dates later.",
            PrimaryButtonText = "Skip",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };

        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            await ViewModel.SkipAsync();
        }
    }

    private async void OnRulesClick(object sender, RoutedEventArgs e) => await ShowRulesAsync();

    private async Task PromptForRulesAsync()
    {
        if (IsLoaded && !_rulesPrompted && ViewModel.Detail?.Viewer.ShowRulesOnEntry == true)
            await ShowRulesAsync();
    }

    private async Task ShowRulesAsync()
    {
        if (_rulesOpen || XamlRoot is null || ViewModel.Detail is not { } detail) return;
        _rulesOpen = true;
        try
        {
            await new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = "Round rules",
                Content = new ScrollViewer { Content = new TextBlock { Text = ViewModel.Rules, TextWrapping = TextWrapping.Wrap } },
                CloseButtonText = "Done",
            }.ShowAsync();
            if (detail.Viewer.ShowRulesOnEntry)
            {
                _rulesPrompted = true;
                await AppServices.Session.Api.MarkRulesSeenAsync(detail.Round.Id);
            }
        }
        catch (Exception ex) { ViewModel.ShowError(ex.Message); }
        finally { _rulesOpen = false; }
    }

    private async void OnTeamCalendarClick(object sender, RoutedEventArgs e)
    {
        if (ViewModel.Detail is not { } detail) return;
        await new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Team calendar",
            Content = new TeamCalendar(detail),
            CloseButtonText = "Done",
        }.ShowAsync();
    }

    // ---- View-model -> view sync -------------------------------------------

    private void OnDetailUpdated(object? sender, EventArgs e)
    {
        MyStatusBar.Severity = ViewModel.MyStatusTone switch
        {
            "success" => InfoBarSeverity.Success,
            "warning" => InfoBarSeverity.Warning,
            "error" => InfoBarSeverity.Error,
            _ => InfoBarSeverity.Informational,
        };

        _ = PromptForRulesAsync();
        ManagerCalendar.Visibility = ViewModel.Detail is { Round.Status: not RoundStatus.Draft }
            ? Visibility.Visible : Visibility.Collapsed;
        EmptyQueue.Visibility = ViewModel.Queue.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        SkipButton.Content = $"Skip {ViewModel.CurrentPersonName}";
        ManagerCalendarLabel.Text = ViewModel.Reviews.Count > 0 ? "View requested dates" : "Team calendar";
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
