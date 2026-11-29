using Microsoft.UI.Xaml.Controls;
using VacayAuction.Core;
using VacayAuction.Core.Api;

namespace VacayAuction.App;

/// <summary>Poor man's DI for a prototype: one shared session for the whole app.</summary>
internal static class AppServices
{
    /// <summary>Set VACAY_API_URL to point at a different backend; editable on the sign-in screen too.</summary>
    public static Session Session { get; } = new Session(CreateApiClient());

    /// <summary>The window-level frame (sign-in page vs. shell).</summary>
    public static Frame? RootFrame { get; set; }

    private static ApiClient CreateApiClient()
    {
        try
        {
            return new ApiClient(Environment.GetEnvironmentVariable("VACAY_API_URL"));
        }
        catch (ApiException)
        {
            // Bad VACAY_API_URL: fall back to the default; the URL can be fixed on the sign-in screen.
            return new ApiClient();
        }
    }
}
