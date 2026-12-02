## 1.0.0

- Initial version.

## 1.0.1

- Name added to org, role and warehouse models.
- Improved example page.

## 1.0.2

- Fix deserializatno process summary, logs can be null

## 1.1.0

- Requests go through one shared `http.Client` (connections are reused) and are
  bounded by a timeout that aborts the request and throws `TimeoutException`:
  `IdempiereClient().configure(connectTimeout:, requestTimeout:, httpClient:, autoRefresh:)`
  and an optional `timeout` on each call. Defaults: 15 s to connect, 60 s per request.
- Error responses always become an `APIException` with the HTTP status, also when
  the body is empty (the `401` of the authentication filter) or not JSON (a proxy
  `502`/`503`/`504`). The message comes from `detail`, then `title`.
  New: `APIException.title`, `type`, `body`, `isUnauthorized`, `isTransient`.
- Session: `Session.refreshToken`, `Session.toStorage()` / `Session.fromStorage()`,
  `IdempiereClient().restoreSession()`, `refreshSession()` (POST /auth/refresh),
  `logout()` (POST /auth/logout), `session`, `hasSession` and `onSessionChanged`.
  A `401` on an authenticated request refreshes the session and retries once.
- `initSession` and `oneStepLogin` only replace the current session when they
  succeed; `oneStepLogin` no longer fails reading a token it does not have yet.
- `IdempiereStateException` (with a clear message) instead of
  `LateInitializationError` when the base URL is not set, or a generic
  `Exception` when there is no session; `isConfigured`.
- `Session` is exported.
- IN operator in `FilterBuilder` and collections of `/views/`.
- Dart SDK `^3.4.0`, `http ^1.5.0`.
