namespace VacayAuction.Core.Api;

/// <summary>
/// Any failure talking to the backend: non-2xx responses (message taken from
/// the { "error": "..." } body), connection failures, timeouts and malformed
/// responses. View models catch this and show <see cref="Exception.Message"/>.
/// </summary>
public sealed class ApiException : Exception
{
    public ApiException(string message, int? statusCode = null, Exception? inner = null)
        : base(message, inner)
    {
        StatusCode = statusCode;
    }

    /// <summary>HTTP status code, or null when no response was received.</summary>
    public int? StatusCode { get; }
}
