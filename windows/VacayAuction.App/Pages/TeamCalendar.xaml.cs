using System.Globalization;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using VacayAuction.Core.Models;

namespace VacayAuction.App.Pages;

public sealed partial class TeamCalendar : UserControl
{
    private readonly RoundDetail _detail;
    private readonly Dictionary<DateOnly, CalendarDay> _days;
    private readonly HashSet<DateOnly> _marked;

    public TeamCalendar(RoundDetail detail)
    {
        _detail = detail;
        _days = detail.Calendar.ToDictionary(day => day.Date);
        var requested = detail.Manager?.Reviews.SelectMany(review => review.Dates).ToHashSet();
        var hasRequests = requested is { Count: > 0 };
        _marked = hasRequests ? requested! : detail.Viewer.ApprovedDates.ToHashSet();

        InitializeComponent();
        MarkedLabel.Text = hasRequests ? "Requested" : "Your days";
        if (_marked.Count == 0)
        {
            MarkedKey.Visibility = Visibility.Collapsed;
            Grid.SetColumn(PartialKey, 0);
            Grid.SetRow(FullKey, 0);
            Grid.SetColumn(FullKey, 1);
            Grid.SetColumn(BlockedKey, 0);
        }
        BlockedKey.Visibility = _days.Values.Any(day => day.Blocked) ? Visibility.Visible : Visibility.Collapsed;

        for (int i = 0; i < 7; i++) Days.ColumnDefinitions.Add(new ColumnDefinition());
        Month.ItemsSource = Enumerable.Range(1, 12)
            .Select(month => new DateOnly(detail.Round.Year, month, 1).ToString("MMMM yyyy")).ToList();
        Month.SelectedIndex = _marked.Count == 0 ? 0 : _marked.Min().Month - 1;
    }

    private void OnPrevious(object sender, RoutedEventArgs e) => Month.SelectedIndex--;
    private void OnNext(object sender, RoutedEventArgs e) => Month.SelectedIndex++;

    private void OnMonthChanged(object sender, SelectionChangedEventArgs e)
    {
        if (Month.SelectedIndex < 0) return;
        var first = new DateOnly(_detail.Round.Year, Month.SelectedIndex + 1, 1);
        var format = CultureInfo.CurrentCulture.DateTimeFormat;
        int start = (int)format.FirstDayOfWeek;
        int offset = ((int)first.DayOfWeek - start + 7) % 7;
        int count = DateTime.DaysInMonth(first.Year, first.Month);

        Previous.IsEnabled = first.Month > 1;
        Next.IsEnabled = first.Month < 12;
        Days.Children.Clear();
        Days.RowDefinitions.Clear();
        int weeks = (offset + count + 6) / 7;
        for (int row = 0; row <= weeks; row++) Days.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        for (int column = 0; column < 7; column++)
        {
            var weekday = (DayOfWeek)((start + column) % 7);
            var header = new TextBlock
            {
                Text = format.GetShortestDayName(weekday),
                HorizontalAlignment = HorizontalAlignment.Center,
                Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
            };
            AutomationProperties.SetName(header, format.GetDayName(weekday));
            Grid.SetColumn(header, column);
            Days.Children.Add(header);
        }
        for (int i = 0; i < count; i++)
        {
            var button = DayButton(first.AddDays(i));
            Grid.SetColumn(button, (offset + i) % 7);
            Grid.SetRow(button, 1 + (offset + i) / 7);
            Days.Children.Add(button);
        }
    }

    private Button DayButton(DateOnly date)
    {
        _days.TryGetValue(date, out var day);
        bool marked = _marked.Contains(date);
        bool blocked = day?.Blocked == true;
        bool full = day?.Full == true;
        int count = day?.Count ?? 0;
        var style = marked ? "MarkedDay" : blocked ? "BlockedDay" : full ? "FullDay" : count > 0 ? "PartlyBookedDay" : "DayButton";
        var number = new TextBlock
        {
            Text = date.Day.ToString(),
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        if (full && !blocked && !marked) number.Style = (Style)Resources["FullDayNumber"];
        var face = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        face.Children.Add(number);
        if (!marked && !blocked && !full && count > 0)
            face.Children.Add(new TextBlock { Text = count.ToString(), FontSize = 10, HorizontalAlignment = HorizontalAlignment.Center });

        var lines = new List<string> { date.ToString("D") };
        if (marked) lines.Add(MarkedLabel.Text);
        int limit = day?.Limit ?? _detail.Round.MaxOffPerDay;
        lines.Add(blocked ? "Not available" : full ? $"Full ({count} of {limit} off)" : $"{count} of {limit} off");
        if (day?.Names.Count > 0) lines.Add(string.Join(", ", day.Names));
        var button = new Button
        {
            Style = (Style)Resources[style],
            Content = face,
            Flyout = new Flyout { Content = new TextBlock { Text = string.Join("\n", lines), TextWrapping = TextWrapping.Wrap } },
        };
        AutomationProperties.SetName(button, string.Join(", ", lines));
        return button;
    }
}
