using System.Diagnostics;
using Microsoft.UI.Xaml;

namespace VacayAuction.App;

public partial class App : Application
{
    private Window? _window;

    public App()
    {
        InitializeComponent();

        // Prototype: log and keep running rather than crash on an unexpected UI exception.
        UnhandledException += (_, e) =>
        {
            Debug.WriteLine($"Unhandled exception: {e.Exception}");
            e.Handled = true;
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        _window = new MainWindow();
        _window.Activate();
    }
}
