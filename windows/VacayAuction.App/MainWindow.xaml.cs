using Microsoft.UI.Xaml;
using VacayAuction.App.Pages;

namespace VacayAuction.App;

public sealed partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
        Title = "Vacation Bidding";
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1280, 860));

        AppServices.RootFrame = RootFrame;
        RootFrame.Navigate(typeof(LoginPage));
    }
}
