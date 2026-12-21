A Dart client to facilitate the consume of idempiere rest api (https://github.com/bxservice/idempiere-rest)

## Features

This package implements some api calls listed in official documentation (https://wiki.idempiere.org/en/REST_Web_Services)

+ One-step log-in
+ Normal log-in
+ Requesting PO Collections
+ Requesting an Individual PO by ID
+ Create a PO
+ Remove a PO
+ Update a PO
+ Processes (also in background, as jobs)
+ idempiere-rest release 14: pagination data, batch requests, attachments,
  archives, printing, uploads in parts, windows (with dry run), password
  reset, menu of the role, workflow, info windows, charts, status lines,
  references, health and administration end points
+ Any other end point through `send` / `requestJson`

## Usage

The main class is IdempiereClient, which is a singleton. Once instanciated, the method setBaseUrl must be called. 

```dart
// instantiate the singleton idempiere client with the API url
IdempiereClient().setBaseUrl("https://mundodocafe.brerp.cloud/api/v1");
```

After that, you can choose between One-step log-in and Normal log-in, depending on your case.

If you already know the parameters (Client, Role, Org, Warehouse, Lang), you can use One-Step log-in: 

```dart
IdempiereClient().oneStepLogin("/auth/tokens", "superuser @ brerp.com.br",
      "cafe123", "1000000", "1000000")
```
To create or update a PO, we have to create a class that extends the abstract class ModelBase and implemented it methods:

```dart
import 'package:idempiere_rest/src/model_base.dart';

class MBPartner extends ModelBase {
    
    late String name;

    MBPartner(Map<String, dynamic> json) : super(json) {
        id = json['id'];
        name = json['Name'];
    }

    @override
    Map<String, dynamic> toJson() {
        return {'Name' : name};
    }

    @override
    MBPartner fromJson(Map<String, dynamic> json) {
        id = json['id'];
        name = json['Name'];
        return this;
    }
}
```

After that, we can do the PO request:

```dart
// getting records
List<MBPartner> records = await IdempiereClient().get<MBPartner>(
          "/models/c_bpartner", (json) => MBPartner(json))

//create a record
MBPartner newRecord = MBPartner();
IdempiereClient().post<MBPartner>("/models/c_bpartner", newRecord); 

//update a record
IdempiereClient().put<MBPartner>("/models/c_bpartner", newRecord);
```

For a complete example, including the Normal log-in and the query options in get requests, see example/idempiere_rest_example.dart 

See the official documentation for more details about the parameters.

### Timeouts

Every request is aborted after a timeout and throws a `TimeoutException`
(15 s to connect and 60 s per request by default):

```dart
IdempiereClient().configure(
    connectTimeout: const Duration(seconds: 10),
    requestTimeout: const Duration(seconds: 30));

// A long process gets its own limit
await IdempiereClient().runProcess("/processes/my-process",
    params: {...}, timeout: const Duration(minutes: 3));
```

### Errors

A response that is not successful throws an `APIException` with the HTTP
status, also when the body is empty or not JSON:

```dart
try {
  await IdempiereClient().post("/models/c_order", order);
} on APIException catch (e) {
  if (e.isTransient) {
    // 408, 429, 502, 503 or 504: try again later
  }
  print("${e.statusCode}: ${e.message}");
}
```

### Reusing a session (no new login)

Save the session and restore it when the app starts again. When the token has
expired, the client refreshes it with the refresh token on the first `401` and
repeats the request.

```dart
// Save it whenever it changes (the refresh token is rotated on every refresh)
IdempiereClient().onSessionChanged =
    (session) => storage.write("session", jsonEncode(session.toStorage()));

// On start-up
IdempiereClient().setBaseUrl("https://my-server/api/v1");
final saved = await storage.read("session");
if (saved != null) {
  IdempiereClient().restoreSession(Session.fromStorage(jsonDecode(saved)));
}

// When done
await IdempiereClient().logout();
```

If the refresh token is no longer valid (by default 1 day without use, or 1
week after the login), the request throws `APIException` with status `401`:
log in again.

### Dates (release 14)

Since idempiere-rest release 14, `DateTime` columns come with the offset of
the server (`2026-12-21T10:00:00-03:00`) and a value sent with `Z` is read
as UTC. Before release 14 the server answered and read its local time with
a literal `Z`. Read and write dates with `IdempiereDateTime`:

```dart
class MOrder extends ModelBase {
  DateTime? dateOrdered;
  MOrder(Map<String, dynamic> json) : super(json) {
    id = json['id'];
    dateOrdered = IdempiereDateTime.parse(json['DateOrdered']); // local time
  }
  @override
  Map<String, dynamic> toJson() =>
      {'DateOrdered': IdempiereDateTime.format(dateOrdered!)}; // UTC, "...Z"
  ...
}

// For a server before release 14
IdempiereClient().configure(dateTimeMode: DateTimeMode.legacy);

// Or find out the version of the server (GET /health: 404 before release 14)
final mode = await IdempiereClient().detectDateTimeMode();
```

### Pagination

```dart
final page = await IdempiereClient()
    .getPage("/models/c_order", (json) => MOrder(json), top: 50, skip: 100);
print("${page.records.length} of ${page.rowCount} (pages: ${page.pageCount})");

// Every record, page by page
final all = await IdempiereClient()
    .getAll("/models/c_tax", JsonRecord.new, orderBy: ["C_Tax_ID"]);
```

### Batch requests

```dart
final results = await IdempiereClient().batch([
  BatchRequest.post("/models/c_bpartner", {"Name": "Acme"},
      responseAlias: "bp"),
  BatchRequest.post("/models/c_bpartner_location",
      {"C_BPartner_ID": BatchRequest.ref("bp"), "C_Location_ID": 109}),
]); // one transaction: throws BatchException and saves nothing on failure
```

### Attachments, archives, printing and uploads

```dart
await IdempiereClient().addAttachment("/models/c_order", 1000, "photo.jpg", bytes);
final files = await IdempiereClient().getAttachments("/models/c_order", 1000);
final pdf = (await IdempiereClient().printRecord("/models/c_order", 1000)).reportBytes;
final link = await IdempiereClient().getArchiveUrl("/models/c_invoice", 1000, 1000123,
    expiresIn: const Duration(minutes: 10)); // no authentication needed

// Large file in parts (SHA-256 checked by the server), attached to the record
await IdempiereClient().uploadFile(bytes, "video.mp4",
    contentType: "video/mp4", tableName: "C_Order", recordId: 1000,
    onProgress: (sent, total) => print("$sent/$total"));
```

### Background processes

```dart
final job = await IdempiereClient().runJob("c_invoice-generate",
    params: {"DateInvoiced": "2026-12-21"}, notification: JobNotification.notice);
final state = await IdempiereClient().getJob(job.id); // state.processing
```

### Other end points

`getMyMenu`, `health`, `getStatusLines`, `getChart`, `getReference`,
`getInfoWindowRecords`, `getWorkflowActivities` / `approveWorkflowActivity`,
`getWindowRecords` / `createWindowRecord(save: false)` (dry run),
`requestPasswordReset` / `verifyPasswordReset` / `completePasswordReset`, and
any other one with `send` / `requestJson`:

```dart
final json = await IdempiereClient().requestJson("GET", "/models/c_order",
    query: {r"$filter": "DocStatus eq 'CO'", r"$top": 5});

// Generate a migration script of the changes (release 14)
IdempiereClient().configure(
    defaultHeaders: MigrationScriptHeaders.of("COF #12345 - New column"));
```

## Contribution

If you find any bugs or have any suggestions, feel free to create an issue or submit a pull request.


