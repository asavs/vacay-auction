using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using VacayAuction.Core.Models;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

public sealed partial class RoundsPage : Page
{
    private readonly DispatcherQueueTimer _timer;
    private int? _selection;
    private int? _displayed;
    private bool _updatingPicker;
    private int _request;

    public RoundsPage()
    {
        InitializeComponent();
        _timer = DispatcherQueue.CreateTimer();
        _timer.Interval = TimeSpan.FromSeconds(15);
        _timer.Tick += async (_, _) => await LoadAsync();
        Loaded += async (_, _) => { _timer.Start(); await LoadAsync(); };
        Unloaded += (_, _) => { _timer.Stop(); _request++; };
    }

    public RoundsViewModel ViewModel { get; } = new(AppServices.Session);

    private async Task LoadAsync()
    {
        var request = ++_request;
        var success = await ViewModel.LoadAsync();
        if (request != _request) return;
        Loading.IsActive = false;
        if (!success || ViewModel.Home is not { } home) return;
        _updatingPicker = true;
        var chosen = home.Years.Any(y => y.Id == _selection) ? _selection : home.HomeId;
        if (YearPicker.ItemsSource is not IReadOnlyList<VacationYear> previous || !previous.SequenceEqual(home.Years))
            YearPicker.ItemsSource = home.Years;
        YearPicker.SelectedValue = chosen;
        YearPicker.Visibility = home.Years.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        _updatingPicker = false;
        SettingsButton.Visibility = home.NextYear.HasValue ? Visibility.Visible : Visibility.Collapsed;
        SetupButton.Visibility = SettingsButton.Visibility;
        EmptyTitle.Text = AppServices.Session.IsManager ? "No vacation years yet" : "Bidding hasn’t opened";
        EmptyState.Visibility = chosen.HasValue ? Visibility.Collapsed : Visibility.Visible;
        ShowYear(chosen);
    }

    private void ShowYear(int? id)
    {
        if (_displayed == id) return;
        _displayed = id;
        if (id.HasValue) YearFrame.Navigate(typeof(RoundDetailPage), id.Value);
        else YearFrame.Content = null;
    }

    private void OnYearChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_updatingPicker || YearPicker.SelectedItem is not VacationYear year) return;
        _selection = year.Id;
        ShowYear(year.Id);
    }

    private async void OnRetry(object sender, RoutedEventArgs e) => await LoadAsync();

    private async void OnAddYear(object sender, RoutedEventArgs e)
    {
        if (ViewModel.Home?.NextYear is not int next) return;
        var name = new TextBox { Header = "Name (optional)", PlaceholderText = $"{next} vacation bid" };
        var year = new NumberBox { Header = "Year", Minimum = 1900, Maximum = 9999, Value = next };
        var limit = new NumberBox { Header = "People off per day", Minimum = 1, Value = 2 };
        var error = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var fields = new StackPanel { Spacing = 12 };
        fields.Children.Add(name);
        fields.Children.Add(year);
        fields.Children.Add(limit);
        fields.Children.Add(error);
        var dialog = new ContentDialog { XamlRoot = XamlRoot, Title = "Add vacation year", Content = fields,
            PrimaryButtonText = "Create", CloseButtonText = "Cancel" };
        dialog.PrimaryButtonClick += async (_, args) =>
        {
            var deferral = args.GetDeferral();
            try
            {
                if (!double.IsFinite(year.Value) || year.Value is < 1900 or > 9999 || year.Value != Math.Truncate(year.Value) ||
                    !double.IsFinite(limit.Value) || limit.Value != Math.Truncate(limit.Value) || limit.Value is < 1 or > int.MaxValue)
                {
                    error.Text = "Enter a whole year and daily limit.";
                    args.Cancel = true;
                    return;
                }
                var created = await ViewModel.CreateAsync(name.Text, (int)year.Value, (int)limit.Value);
                _selection = created.Id;
                await LoadAsync();
            }
            catch (Exception ex) { error.Text = ex.Message; args.Cancel = true; }
            finally { deferral.Complete(); }
        };
        await dialog.ShowAsync();
    }
}
