using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using VacayAuction.Core.ViewModels;

namespace VacayAuction.App.Pages;

/// <summary>Manager settings: the sign-in passcode.</summary>
public sealed partial class SettingsPage : Page
{
    public SettingsPage()
    {
        InitializeComponent();
    }

    public SettingsViewModel ViewModel { get; } = new SettingsViewModel(AppServices.Session);

    private async void OnSaveClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.SaveAsync();
    }

    private async void OnTurnOffClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.TurnOffAsync();
    }
}
