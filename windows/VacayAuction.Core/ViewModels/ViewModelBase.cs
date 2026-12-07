using CommunityToolkit.Mvvm.ComponentModel;
using VacayAuction.Core.Api;

namespace VacayAuction.Core.ViewModels;

/// <summary>Busy flag + error surface shared by every screen.</summary>
public abstract partial class ViewModelBase : ObservableObject
{
    [ObservableProperty]
    private bool isBusy;

    [ObservableProperty]
    private string errorMessage = "";

    /// <summary>Bound TwoWay to an InfoBar's IsOpen so the user can dismiss it.</summary>
    [ObservableProperty]
    private bool isErrorOpen;

    /// <summary>A short confirmation, e.g. "Added Avery Chen." Bound to an informational InfoBar.</summary>
    [ObservableProperty]
    private string statusMessage = "";

    [ObservableProperty]
    private bool isStatusOpen;

    public void ShowStatus(string message)
    {
        StatusMessage = message;
        IsStatusOpen = true;
    }

    public void ClearStatus()
    {
        IsStatusOpen = false;
        StatusMessage = "";
    }

    public void ShowError(string message)
    {
        ErrorMessage = message;
        IsErrorOpen = true;
    }

    public void ClearError()
    {
        IsErrorOpen = false;
        ErrorMessage = "";
    }

    /// <summary>Runs an API action, turning failures into a visible error message.</summary>
    /// <returns>true if the action completed without throwing.</returns>
    protected async Task<bool> RunAsync(Func<Task> action, bool showBusy = true)
    {
        if (showBusy)
        {
            IsBusy = true;
        }

        try
        {
            await action();
            return true;
        }
        catch (ApiException ex)
        {
            ShowError(ex.Message);
            return false;
        }
        catch (Exception ex)
        {
            ShowError("Unexpected error: " + ex.Message);
            return false;
        }
        finally
        {
            if (showBusy)
            {
                IsBusy = false;
            }
        }
    }

    /// <summary>NumberBox values are doubles (NaN when empty); convert to a bounded int.</summary>
    protected static bool TryGetWholeNumber(double value, int min, int max, out int result)
    {
        result = 0;
        if (double.IsNaN(value) || double.IsInfinity(value))
        {
            return false;
        }

        var rounded = Math.Round(value);
        if (rounded < min || rounded > max)
        {
            return false;
        }

        result = (int)rounded;
        return true;
    }
}
