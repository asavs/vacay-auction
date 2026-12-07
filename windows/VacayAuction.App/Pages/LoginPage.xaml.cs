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

        var outcome = await ViewModel.SignInAsync(item);
        if (outcome == SignInOutcome.PasscodeRequired && await PromptForPasscodeAsync(item))
        {
            EnterShell();
        }
        else if (outcome == SignInOutcome.Success)
        {
            EnterShell();
        }
    }

    /// <summary>Ask for the manager passcode until it works, the user cancels, or another error appears.</summary>
    private async Task<bool> PromptForPasscodeAsync(StaffItemViewModel item)
    {
        var passcodeBox = new PasswordBox { Header = "Passcode" };
        var error = new TextBlock
        {
            Visibility = Visibility.Collapsed,
            Foreground = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Red),
            TextWrapping = TextWrapping.Wrap,
        };
        var content = new StackPanel { Spacing = 12 };
        content.Children.Add(new TextBlock { Text = "Manager access needs the passcode." });
        content.Children.Add(error);
        content.Children.Add(passcodeBox);

        while (true)
        {
            var dialog = new ContentDialog
            {
                Title = "Manager passcode",
                Content = content,
                PrimaryButtonText = "Sign in",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary,
                XamlRoot = XamlRoot,
            };

            var result = await dialog.ShowAsync();
            if (result != ContentDialogResult.Primary)
            {
                return false;
            }

            var outcome = await ViewModel.SignInAsync(item, passcodeBox.Password);
            if (outcome == SignInOutcome.Success)
            {
                return true;
            }

            if (outcome != SignInOutcome.PasscodeRequired)
            {
                return false;
            }

            error.Text = "That passcode didn’t match. Try again.";
            error.Visibility = Visibility.Visible;
            passcodeBox.Password = "";
        }
    }

    /// <summary>Anyone can ask to be added; the manager approves the request later.</summary>
    private async void OnJoinClick(object sender, RoutedEventArgs e)
    {
        while (true)
        {
            var nameBox = new TextBox { Header = "Name" };
            var emailBox = new TextBox { Header = "Email", PlaceholderText = "optional" };
            var error = new TextBlock
            {
                Visibility = Visibility.Collapsed,
                Foreground = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Red),
                TextWrapping = TextWrapping.Wrap,
            };

            var content = new StackPanel { Spacing = 12 };
            content.Children.Add(error);
            content.Children.Add(nameBox);
            content.Children.Add(emailBox);

            var dialog = new ContentDialog
            {
                Title = "Add my name",
                Content = content,
                PrimaryButtonText = "Send",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary,
                XamlRoot = XamlRoot,
            };

            var result = await dialog.ShowAsync();
            if (result != ContentDialogResult.Primary)
            {
                return;
            }

            if (nameBox.Text.Trim().Length == 0)
            {
                error.Text = "Enter your name.";
                error.Visibility = Visibility.Visible;
                continue;
            }

            if (await ViewModel.JoinAsync(nameBox.Text, emailBox.Text))
            {
                // The confirmation InfoBar ("Sent. …") is already showing.
                return;
            }

            // A server error (for example a duplicate email) is in the InfoBar; reopen for a retry.
            error.Text = ViewModel.ErrorMessage;
            error.Visibility = Visibility.Visible;
        }
    }

    private void EnterShell()
    {
        Frame.Navigate(typeof(ShellPage));
        Frame.BackStack.Clear();
    }
}
