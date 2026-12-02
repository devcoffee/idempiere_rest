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
+ Processes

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

## Contribution

If you find any bugs or have any suggestions, feel free to create an issue or submit a pull request.


