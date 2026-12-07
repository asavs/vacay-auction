using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

/// <summary>Signed-in shell: left nav (Rounds, Staff for managers, Switch user) + content frame.</summary>
public sealed partial class ShellPage : Page
{
    public ShellPage()
    {
        InitializeComponent();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);

        var session = AppServices.Session;
        var user = session.CurrentUser;
        NavView.PaneTitle = user is null
            ? ""
            : $"{user.Name} ({Display.RoleText(user.Role)})";
        StaffItem.Visibility = session.IsManager ? Visibility.Visible : Visibility.Collapsed;
        ActivityItem.Visibility = session.IsManager ? Visibility.Visible : Visibility.Collapsed;
        SettingsItem.Visibility = session.IsManager ? Visibility.Visible : Visibility.Collapsed;

        NavView.SelectedItem = RoundsItem;
        ContentFrame.Navigate(typeof(RoundsPage));
    }

    private void OnItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        var tag = args.InvokedItemContainer?.Tag as string;
        switch (tag)
        {
            case "rounds":
                NavigateTo(typeof(RoundsPage));
                break;
            case "staff":
                NavigateTo(typeof(StaffPage));
                break;
            case "activity":
                NavigateTo(typeof(ActivityPage));
                break;
            case "settings":
                NavigateTo(typeof(SettingsPage));
                break;
            case "switch":
                AppServices.RootFrame?.Navigate(typeof(LoginPage));
                AppServices.RootFrame?.BackStack.Clear();
                break;
        }
    }

    private void NavigateTo(Type pageType)
    {
        if (ContentFrame.CurrentSourcePageType != pageType)
        {
            ContentFrame.Navigate(pageType);
        }
    }

    private void OnBackRequested(NavigationView sender, NavigationViewBackRequestedEventArgs args)
    {
        if (ContentFrame.CanGoBack)
        {
            ContentFrame.GoBack();
        }
    }

    private void OnContentNavigated(object sender, NavigationEventArgs e)
    {
        NavView.IsBackEnabled = ContentFrame.CanGoBack;

        if (e.SourcePageType == typeof(StaffPage))
        {
            NavView.SelectedItem = StaffItem;
        }
        else if (e.SourcePageType == typeof(ActivityPage))
        {
            NavView.SelectedItem = ActivityItem;
        }
        else if (e.SourcePageType == typeof(SettingsPage))
        {
            NavView.SelectedItem = SettingsItem;
        }
        else
        {
            NavView.SelectedItem = RoundsItem;
        }
    }
}
