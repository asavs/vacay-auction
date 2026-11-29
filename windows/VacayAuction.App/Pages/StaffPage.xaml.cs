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
}
