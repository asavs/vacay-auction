using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

public sealed partial class RoundsPage : Page
{
    public RoundsPage()
    {
        InitializeComponent();
    }

    public RoundsViewModel ViewModel { get; } = new RoundsViewModel(AppServices.Session);

    protected override async void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        await ViewModel.LoadAsync();
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.LoadAsync();
    }

    private async void OnCreateClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.CreateAsync();
    }

    private void OnRoundClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is RoundItemViewModel round)
        {
            Frame.Navigate(typeof(RoundDetailPage), round.Id);
        }
    }
}
