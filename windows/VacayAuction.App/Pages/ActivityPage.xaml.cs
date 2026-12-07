using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

/// <summary>Manager: everything that has happened, newest first.</summary>
public sealed partial class ActivityPage : Page
{
    public ActivityPage()
    {
        InitializeComponent();
    }

    public ActivityViewModel ViewModel { get; } = new ActivityViewModel(AppServices.Session);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        await ViewModel.LoadAsync();
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.LoadAsync();
    }
}
