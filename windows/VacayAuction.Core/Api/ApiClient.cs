using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using VacayAuction.Core.Models;

namespace VacayAuction.Core.Api;

/// <summary>
/// Thin HttpClient wrapper over the vacation-bidding REST API.
/// Every call except GET /api/staff and POST /api/join sends "X-Staff-Id: {StaffId}",
/// and a manager with a passcode also sends "X-Staff-Passcode".
/// </summary>
public sealed class ApiClient : IDisposable
{
    public const string DefaultBaseUrl = "http://localhost:18427";

    /// <summary>The 401 message the server uses when a manager passcode is needed.</summary>
    public const string PasscodeRequiredMessage = "manager passcode required";

    public static readonly JsonSerializerOptions JsonOptions = CreateJsonOptions();

    /// <summary>True when a failed call only needs the manager's passcode.</summary>
    public static bool IsPasscodeRequired(ApiException ex) =>
        ex.StatusCode == 401 && string.Equals(ex.Message, PasscodeRequiredMessage, StringComparison.Ordinal);

    private HttpClient _http;

    public ApiClient(string? baseUrl = null)
    {
        BaseUri = NormalizeBaseUrl(string.IsNullOrWhiteSpace(baseUrl) ? DefaultBaseUrl : baseUrl);
        _http = CreateHttpClient(BaseUri);
    }

    /// <summary>Base URL, always ending in '/'.</summary>
    public Uri BaseUri { get; private set; }

    /// <summary>The "logged in" staff member; sent as X-Staff-Id.</summary>
    public int? StaffId { get; set; }

    /// <summary>The manager's passcode, sent as X-Staff-Passcode when set.</summary>
    public string? Passcode { get; set; }

    /// <summary>Points the client at a different server. Throws ApiException if the URL is invalid.</summary>
    public void SetBaseUrl(string baseUrl)
    {
        var uri = NormalizeBaseUrl(baseUrl);
        if (uri == BaseUri)
        {
            return;
        }

        // HttpClient.BaseAddress cannot change after the first request, so swap the client.
        var old = _http;
        _http = CreateHttpClient(uri);
        BaseUri = uri;
        old.Dispose();
    }

    public void Dispose() => _http.Dispose();

    // ---- Staff -------------------------------------------------------------

    public Task<List<Staff>> GetStaffAsync(CancellationToken ct = default) =>
        SendAsync<List<Staff>>(HttpMethod.Get, "api/staff", null, requireAuth: false, ct);

    public Task<Staff> CreateStaffAsync(CreateStaffRequest request, CancellationToken ct = default) =>
        SendAsync<Staff>(HttpMethod.Post, "api/staff", request, requireAuth: true, ct);

    public Task<Staff> GetMeAsync(CancellationToken ct = default) =>
        SendAsync<Staff>(HttpMethod.Get, "api/me", null, requireAuth: true, ct);

    /// <summary>Ask to be added to the list. No sign-in needed; the manager approves it.</summary>
    public Task<JoinRequest> JoinAsync(JoinRequestRequest request, CancellationToken ct = default) =>
        SendAsync<JoinRequest>(HttpMethod.Post, "api/join", request, requireAuth: false, ct);

    public Task<List<JoinRequest>> GetJoinRequestsAsync(CancellationToken ct = default) =>
        SendAsync<List<JoinRequest>>(HttpMethod.Get, "api/join-requests", null, requireAuth: true, ct);

    public Task<Staff> ApproveJoinAsync(int id, CancellationToken ct = default) =>
        SendAsync<Staff>(HttpMethod.Post, Path("api/join-requests/{0}/approve", id), null, requireAuth: true, ct);

    public Task<bool> RejectJoinAsync(int id, CancellationToken ct = default) =>
        SendAsync<bool>(HttpMethod.Post, Path("api/join-requests/{0}/reject", id), null, requireAuth: true, ct);

    /// <summary>Change a person's details; null fields stay as they are.</summary>
    public Task<Staff> UpdateStaffAsync(int id, StaffUpdateRequest request, CancellationToken ct = default) =>
        SendAsync<Staff>(HttpMethod.Put, Path("api/staff/{0}", id), request, requireAuth: true, ct);

    public Task<bool> DeleteStaffAsync(int id, CancellationToken ct = default) =>
        SendAsync<bool>(HttpMethod.Delete, Path("api/staff/{0}", id), null, requireAuth: true, ct);

    /// <summary>Set or clear (null) this manager's sign-in passcode.</summary>
    public Task<bool> SetMyPasscodeAsync(string? passcode, CancellationToken ct = default) =>
        SendAsync<bool>(HttpMethod.Put, "api/me/passcode", new PasscodeRequest(passcode), requireAuth: true, ct);

    /// <summary>The manager's activity log, newest first.</summary>
    public Task<List<ActivityEvent>> GetEventsAsync(CancellationToken ct = default) =>
        SendAsync<List<ActivityEvent>>(HttpMethod.Get, "api/events", null, requireAuth: true, ct);

    // ---- Rounds ------------------------------------------------------------

    public Task<YearHome> GetYearHomeAsync(CancellationToken ct = default) =>
        SendAsync<YearHome>(HttpMethod.Get, "api/years", null, requireAuth: true, ct);

    public Task<List<Round>> GetRoundsAsync(CancellationToken ct = default) =>
        SendAsync<List<Round>>(HttpMethod.Get, "api/rounds", null, requireAuth: true, ct);

    public Task<Round> CreateRoundAsync(CreateRoundRequest request, CancellationToken ct = default) =>
        SendAsync<Round>(HttpMethod.Post, "api/rounds", request, requireAuth: true, ct);

    public Task<RoundDetail> GetRoundAsync(int roundId, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Get, Path("api/rounds/{0}", roundId), null, requireAuth: true, ct);

    public Task<bool> MarkRulesSeenAsync(int roundId, CancellationToken ct = default) =>
        SendAsync<bool>(HttpMethod.Put, Path("api/rounds/{0}/rules-seen", roundId), null, requireAuth: true, ct);

    public Task<RoundDetail> OpenRoundAsync(int roundId, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Post, Path("api/rounds/{0}/open", roundId), null, requireAuth: true, ct);

    public Task<RoundDetail> SkipCurrentAsync(int roundId, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Post, Path("api/rounds/{0}/skip", roundId), null, requireAuth: true, ct);

    // ---- Bids --------------------------------------------------------------

    public Task<Bid> SubmitBidAsync(int roundId, IReadOnlyList<DateOnly> dates, CancellationToken ct = default) =>
        SendAsync<Bid>(HttpMethod.Post, Path("api/rounds/{0}/bids", roundId), new SubmitBidRequest(dates), requireAuth: true, ct);

    public Task<RoundDetail> ApproveBidAsync(int bidId, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Post, Path("api/bids/{0}/approve", bidId), null, requireAuth: true, ct);

    public Task<RoundDetail> ReturnBidAsync(int bidId, string note, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Post, Path("api/bids/{0}/return", bidId), new ReturnBidRequest(note), requireAuth: true, ct);

    public Task<RoundDetail> WithdrawBidAsync(int bidId, CancellationToken ct = default) =>
        SendAsync<RoundDetail>(HttpMethod.Post, Path("api/bids/{0}/withdraw", bidId), null, requireAuth: true, ct);

    // ---- Plumbing ----------------------------------------------------------

    private async Task<T> SendAsync<T>(HttpMethod method, string path, object? body, bool requireAuth, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(method, path);
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));

        if (requireAuth)
        {
            if (StaffId is not int staffId)
            {
                throw new ApiException("No user selected. Pick who you are first.");
            }

            request.Headers.Add("X-Staff-Id", staffId.ToString(CultureInfo.InvariantCulture));
            if (!string.IsNullOrEmpty(Passcode))
            {
                request.Headers.Add("X-Staff-Passcode", Passcode);
            }
        }

        if (body is not null)
        {
            var json = JsonSerializer.Serialize(body, body.GetType(), JsonOptions);
            request.Content = new StringContent(json, Encoding.UTF8, "application/json");
        }

        HttpResponseMessage response;
        try
        {
            response = await _http.SendAsync(request, ct).ConfigureAwait(false);
        }
        catch (HttpRequestException ex)
        {
            throw new ApiException($"Could not reach the server at {BaseUri}: {ex.Message}", null, ex);
        }
        catch (TaskCanceledException ex) when (!ct.IsCancellationRequested)
        {
            throw new ApiException($"The server at {BaseUri} took too long to respond.", null, ex);
        }

        using (response)
        {
            var text = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            var status = (int)response.StatusCode;

            if (!response.IsSuccessStatusCode)
            {
                throw new ApiException(ExtractErrorMessage(text, response), status);
            }

            T? result;
            try
            {
                result = JsonSerializer.Deserialize<T>(text, JsonOptions);
            }
            catch (JsonException ex)
            {
                throw new ApiException($"Unexpected response from {method} /{path}: {ex.Message}", status, ex);
            }

            if (result is null)
            {
                throw new ApiException($"Empty response from {method} /{path}.", status);
            }

            return result;
        }
    }

    private static string ExtractErrorMessage(string body, HttpResponseMessage response)
    {
        if (!string.IsNullOrWhiteSpace(body))
        {
            try
            {
                var error = JsonSerializer.Deserialize<ApiError>(body, JsonOptions);
                if (!string.IsNullOrWhiteSpace(error?.Error))
                {
                    return error!.Error!;
                }
            }
            catch (JsonException)
            {
                // Not JSON; fall through to the raw text below.
            }

            if (body.Length <= 300)
            {
                return body.Trim();
            }
        }

        return $"Request failed: {(int)response.StatusCode} {response.ReasonPhrase}";
    }

    private static string Path(string format, int id) =>
        string.Format(CultureInfo.InvariantCulture, format, id);

    private static Uri NormalizeBaseUrl(string baseUrl)
    {
        var trimmed = baseUrl.Trim();
        if (!trimmed.EndsWith('/'))
        {
            trimmed += "/";
        }

        if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri)
            || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            throw new ApiException($"\"{baseUrl}\" is not a valid http(s) URL.");
        }

        return uri;
    }

    private static HttpClient CreateHttpClient(Uri baseUri) => new()
    {
        BaseAddress = baseUri,
        Timeout = TimeSpan.FromSeconds(15),
    };

    private static JsonSerializerOptions CreateJsonOptions()
    {
        var options = new JsonSerializerOptions(JsonSerializerDefaults.Web)
        {
            PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        };
        options.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.SnakeCaseLower));
        return options;
    }
}
