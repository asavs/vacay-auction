using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

public sealed partial class LoginPage : Page
{
    public LoginPage()
    {
        InitializeComponent();
    }

    public LoginViewModel ViewModel { get; } = new LoginViewModel(AppServices.Session);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);

        // Arriving here (first launch or "Switch user") always signs the previous user out.
        AppServices.Session.SignOut();
        await ViewModel.LoadAsync();
    }

    private async void OnConnectClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.LoadAsync();
    }

    private async void OnStaffClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not StaffItemViewModel item)
        {
            return;
        }

        if (await ViewModel.SignInAsync(item))
        {
            Frame.Navigate(typeof(ShellPage));
            Frame.BackStack.Clear();
        }
    }
}
