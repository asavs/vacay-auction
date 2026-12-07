# Vacay Auction: Windows client (WinUI 3)

Native Windows desktop frontend for the vacation-bidding prototype. Talks to the
Rust backend over its JSON API (default `http://localhost:18427`).

> The Core project builds on macOS. The full WinUI build and visual checks require Windows.

## Prerequisites

- Windows 10 version 2004 (build 19041) or later, or Windows 11
- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)
- Windows App SDK build support. Either:
  - **Visual Studio 2022** (17.8+) with the **.NET desktop development** workload
    and the **Windows App SDK C# Templates** component (in the workload's optional
    components), or
  - just the .NET 8 SDK: the Windows App SDK comes from NuGet
    (`Microsoft.WindowsAppSDK` 1.5), restored automatically by `dotnet build`.
- The backend running (see `../backend`), listening on `http://localhost:18427`.

The app is **unpackaged** (`WindowsPackageType=None`) and bundles the Windows
App SDK runtime (`WindowsAppSDKSelfContained=true`), so there is no MSIX,
certificate or separate runtime install.

## Build and run

From this `windows/` folder:

```powershell
dotnet build VacayAuction.sln -c Debug -p:Platform=x64
dotnet run --project VacayAuction.App -p:Platform=x64
```

On an ARM64 machine use `-p:Platform=ARM64`. The app project defaults to x64 if no
platform is given. WinUI does not support `AnyCPU`.

In Visual Studio: open `VacayAuction.sln`, pick `Debug | x64`, set
`VacayAuction.App` as the startup project, press F5.

To point at a different backend, set `VACAY_API_URL` before launching, or edit
the **Server** box on the sign-in screen and click **Connect**:

```powershell
$env:VACAY_API_URL = "http://192.168.1.20:18427"
dotnet run --project VacayAuction.App -p:Platform=x64
```

`VacayAuction.Core` has no Windows dependencies and builds anywhere with
`dotnet build VacayAuction.Core`.

## Layout

```
VacayAuction.sln
VacayAuction.Core/          net8.0 class library (no Windows deps)
  Models/Models.cs          API records (snake_case JSON, DateOnly dates, string enums)
  Api/ApiClient.cs          HttpClient wrapper; sends X-Staff-Id; maps {"error"} to ApiException
  Session.cs                the "signed-in" staff member
  ViewModels/               CommunityToolkit.Mvvm view models + display/banner helpers
VacayAuction.App/           WinUI 3 app (net8.0-windows10.0.19041.0, unpackaged)
  App.xaml, MainWindow.xaml window + root frame
  AppServices.cs            shared Session, root frame
  Pages/LoginPage           "Who are you?" picker, "Add my name" join request, manager passcode prompt
  Pages/ShellPage           NavigationView: Rounds, Staff / Activity / Settings (managers), Switch user
  Pages/RoundsPage          bidding home, year picker and manager setup
  Pages/RoundDetailPage     queue, manager actions, day picker, 5-second polling
  Pages/StaffPage           join requests, staff list, add/edit/remove (manager)
  Pages/ActivityPage        the activity log, newest first (manager)
  Pages/SettingsPage        manager passcode
```

## Using it

1. Choose a profile. This prototype identifies the caller with `X-Staff-Id`.
   Someone new taps **Add my name**; the manager approves the request under
   **Waiting for you** in the staff directory.
2. A manager with a passcode set is asked for it when signing in; every manager
   call then carries it as `X-Staff-Passcode`. Set or clear it in **Settings**.
3. Managers can create and open rounds, approve bids, request changes with a note,
   skip a turn, and edit or remove people (removal is refused while the person has
   bids or the current turn; a rank change waits until no round is open).
4. **Activity** lists every change in plain words, newest first.
5. Staff can check their place in the bidding order, select dates, withdraw a pending bid, or bid late after a skipped turn.
6. The round screen refreshes every five seconds. **Switch profile** returns to the picker.

## If the first build fails

Most likely spots, in order:

1. **Platform / RuntimeIdentifier** (`VacayAuction.App.csproj`). If you see
   errors about `AnyCPU` or a missing runtime identifier, pass
   `-p:Platform=x64` explicitly or delete the `Platform`/`RuntimeIdentifier`
   defaults and use Visual Studio's `x64` configuration.
2. **Package versions.** `Microsoft.WindowsAppSDK` 1.5.240802000 and
   `Microsoft.Windows.SDK.BuildTools` 10.0.22621.3233. Bumping to a newer
   1.5/1.6 is fine. 1.6+ may also need
   `<WindowsSdkPackageVersion>10.0.19041.38</WindowsSdkPackageVersion>`.
3. **x:Bind compile errors** (XAML compiler, reported against `*.xaml` or
   `*.g.cs`). Every binding targets a public property on the page's
   `ViewModel` or on a record in `VacayAuction.Core.ViewModels`.
4. **`MainWindow.AppWindow.Resize`** needs Windows App SDK 1.3+. Delete that
   line if it gives trouble.
5. **CalendarView date handling** (`RoundDetailPage.xaml.cs`, `ToOffset` /
   `ToDateOnly`). Builds fine but may be off by one day in some time zones.
   Check that the day you click is the day that gets submitted.

Unexpected UI exceptions are logged to the debug output and swallowed
(`App.xaml.cs`), so check the Output window if something silently does nothing.
