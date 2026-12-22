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

## 1.2.0

Support for the end points and behaviour of idempiere-rest **release 14**
(`devcoffee/idempiere-rest`, branch `release-14`). The methods of 1.1.0 keep
their behaviour; the new end points answer `404` on older servers.

- **Dates**: `IdempiereDateTime.parse` / `format` / `formatDate` and
  `DateTimeMode` (`configure(dateTimeMode:)`). Since release 14 the server
  answers `DateTime` columns with its real offset (`...T10:00:00-03:00`) and
  reads `Z` as UTC; before, it answered and read its local time followed by a
  literal `Z`. Use these helpers instead of `DateTime.parse` and a fixed
  `'Z'` pattern; `DateTimeMode.legacy` keeps the old behaviour.
  `detectDateTimeMode()` finds out the version of the server (GET `/health`,
  `404` before release 14) and sets the mode, for an app that talks to
  servers of both versions during a migration.
- **Queries**: `getPage` (`QueryResult` with `row-count`, `page-count`,
  `records-size`, `skip-records`), `getAll` (every page), `count`,
  `getProperty` (`/{id}/{column}`), `label`/`showLabel` (AD_Label) in `get`,
  `getRecord`/`delete` by UUID, `JsonRecord` for records without a model
  class, child tab (`childtab-records`) and info window collections.
- **Batch**: `batch([BatchRequest...], transaction:)` with references to
  earlier answers (`BatchRequest.ref("alias", r"$.id")`); `BatchException`
  with the answer of each request.
- **Attachments and archives**: `getAttachments`, `getAttachment`,
  `addAttachment`, `deleteAttachment(s)`, `get/addAttachmentsZip`,
  `getArchives`, `getArchive`, `getArchiveUrl` (presigned link),
  `printRecord`, `getYamlSchema`, `getModels`, `getViews`.
- **Uploads in parts** (`/uploads`): `uploadFile` (parts with SHA-256,
  resume, progress, copy to attachment/image/archive of a record) and the
  low-level `initUpload`, `uploadChunk`, `getUpload`, `getPendingUploads`,
  `cancelUpload`, `getUploadedFile`, `copyUpload`.
- **Processes**: background jobs (`runJob`, `getJobs`, `getJob`,
  `JobNotification`), `getProcesses`, `getProcess`, tasks (`getTasks`,
  `getTask`, `runTask`). `ProcessSummary` now reads `reportFile`,
  `reportFileName` and `reportFileLength` (they were ignored) and offers
  `reportBytes`/`exportBytes`; `runProcess` without params sends `{}`.
- **Windows**: records, tabs, fields, child tabs, print and dry run
  (`save: false`, `$save=false`).
- **Auth**: password reset by e-mail code (`requestPasswordReset`,
  `verifyPasswordReset`, `completePasswordReset`), `getClientLanguage`,
  `getJwk`.
- **Others**: `getMyMenu` (`/menutree/me`), `getMenuTree`, `health`, status
  lines, charts, references, info windows, forms, workflow activities
  (approve, reject, forward, acknowledge, user choice), server files, caches,
  server jobs, schedulers and cluster nodes.
- **Any end point**: `send`, `requestJson`, `requestBytes`, `url`; headers on
  every request with `configure(defaultHeaders:)`, such as
  `MigrationScriptHeaders.of("COF #123 - ...")` to generate migration
  scripts.
- New dependency: `crypto` (SHA-256 of the uploads).
