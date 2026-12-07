using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

public sealed partial class StaffPage : Page
{
    public StaffPage()
    {
        InitializeComponent();
    }

    public StaffListViewModel ViewModel { get; } = new StaffListViewModel(AppServices.Session);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        await ViewModel.LoadAsync();
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.LoadAsync();
    }

    private async void OnAddClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.CreateAsync();
    }

    private async void OnApproveJoinClick(object sender, RoutedEventArgs e)
    {
        if (FindRequest(sender) is { } request)
        {
            await ViewModel.ApproveJoinAsync(request);
        }
    }

    private async void OnDeclineJoinClick(object sender, RoutedEventArgs e)
    {
        if (FindRequest(sender) is { } request)
        {
            await ViewModel.DeclineJoinAsync(request);
        }
    }

    private JoinRequestItemViewModel? FindRequest(object sender)
    {
        var id = GetTagInt(sender);
        return id is null ? null : ViewModel.JoinRequests.FirstOrDefault(r => r.Id == id);
    }

    private static int? GetTagInt(object sender)
    {
        if (sender is FrameworkElement element && element.Tag is int id)
        {
            return id;
        }

        return null;
    }

    /// <summary>Tapping a person opens the edit dialog (manager only, like the whole page).</summary>
    private async void OnStaffClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not StaffItemViewModel item)
        {
            return;
        }

        var staff = (await AppServices.Session.Api.GetStaffAsync()).FirstOrDefault(s => s.Id == item.Id);
        if (staff is null)
        {
            return;
        }

        var nameBox = new TextBox { Header = "Name", Text = staff.Name };
        var emailBox = new TextBox { Header = "Email", Text = staff.Email };
        var rankBox = new NumberBox
        {
            Header = "Seniority rank",
            Minimum = 1,
            SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Compact,
            Value = staff.SeniorityRank,
        };
        var daysBox = new NumberBox
        {
            Header = "Vacation days",
            Minimum = 0,
            Maximum = 366,
            SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Compact,
            Value = staff.AllotmentDays,
        };
        var managerBox = new CheckBox { Content = "Manager", IsChecked = staff.IsManager };
        var removeButton = new Button
        {
            Content = "Remove from the list",
            HorizontalAlignment = HorizontalAlignment.Left,
            Foreground = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Red),
        };
        var error = new TextBlock
        {
            Visibility = Visibility.Collapsed,
            Foreground = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Red),
            TextWrapping = TextWrapping.Wrap,
        };

        var grid = new Grid { ColumnSpacing = 12, RowSpacing = 10 };
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        for (var i = 0; i < 4; i++)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        }

        Grid.SetRow(nameBox, 0);
        grid.Children.Add(nameBox);
        Grid.SetRow(emailBox, 0);
        Grid.SetColumn(emailBox, 1);
        grid.Children.Add(emailBox);
        Grid.SetRow(rankBox, 1);
        grid.Children.Add(rankBox);
        Grid.SetRow(daysBox, 1);
        Grid.SetColumn(daysBox, 1);
        grid.Children.Add(daysBox);
        Grid.SetRow(managerBox, 2);
        grid.Children.Add(managerBox);
        Grid.SetRow(removeButton, 3);
        grid.Children.Add(removeButton);

        var panel = new StackPanel { Spacing = 12 };
        panel.Children.Add(error);
        panel.Children.Add(grid);

        var dialog = new ContentDialog
        {
            Title = "Edit person",
            Content = panel,
            PrimaryButtonText = "Save",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary,
            XamlRoot = XamlRoot,
        };

        // Removal needs its own confirmation dialog, and only one ContentDialog may
        // be open at a time — so remember the request, close the editor, confirm, and
        // reopen the editor if the removal is cancelled.
        var removeRequested = false;
        removeButton.Click += (_, _) =>
        {
            removeRequested = true;
            dialog.Hide();
        };

        while (true)
        {
            removeRequested = false;
            var result = await dialog.ShowAsync();
            if (removeRequested)
            {
                var confirm = new ContentDialog
                {
                    Title = $"Remove {staff.Name}?",
                    Content = "They come off the list and can’t sign in any more. Their name stays in the activity log.",
                    PrimaryButtonText = "Remove",
                    CloseButtonText = "Cancel",
                    DefaultButton = ContentDialogButton.Close,
                    XamlRoot = XamlRoot,
                };

                if (await confirm.ShowAsync() == ContentDialogResult.Primary)
                {
                    if (await ViewModel.RemoveStaffAsync(staff.Id, staff.Name))
                    {
                        return;
                    }

                    error.Text = ViewModel.ErrorMessage;
                    error.Visibility = Visibility.Visible;
                }

                continue;
            }

            if (result != ContentDialogResult.Primary)
            {
                return;
            }

            var saved = await ViewModel.SaveStaffAsync(
                staff.Id, nameBox.Text, emailBox.Text, rankBox.Value, daysBox.Value, managerBox.IsChecked == true);
            if (saved)
            {
                return;
            }

            error.Text = ViewModel.ErrorMessage;
            error.Visibility = Visibility.Visible;
        }
    }
}
