import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:idempiere_rest/idempiere_rest.dart';
import 'package:test/test.dart';

/// Requests received by the fake server.
final List<http.Request> requests = [];

/// Answers of the fake server, by "METHOD path" (path without the base).
final Map<String, http.Response Function(http.Request)> routes = {};

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {"content-type": "application/json; charset=utf-8"});

void main() {
  const base = "https://erp.example.com/api/v1";

  setUp(() {
    requests.clear();
    routes.clear();
    IdempiereDateTime.mode = DateTimeMode.release14;
    IdempiereClient()
      ..setBaseUrl(base)
      ..configure(
          defaultHeaders: const {},
          httpClient: MockClient((request) async {
            requests.add(request);
            final path = Uri.decodeComponent(request.url.path)
                .replaceFirst("/api/v1", "");
            final handler = routes["${request.method} $path"];
            if (handler == null) return http.Response("not found: $path", 404);
            return handler(request);
          }))
      ..restoreSession(Session("token-1", 11, 102));
  });

  group("queries", () {
    test("getPage reads the pagination and getAll reads every page", () async {
      routes["GET /models/c_order"] = (r) {
        final skip = int.parse(r.url.queryParameters[r"$skip"] ?? "0");
        final records = [
          for (var i = skip; i < skip + 2 && i < 5; i++) {"id": i + 1}
        ];
        return jsonResponse({
          "page-count": 3,
          "records-size": 2,
          "skip-records": skip,
          "row-count": 5,
          "array-count": records.length,
          "records": records,
        });
      };

      final page = await IdempiereClient()
          .getPage("/models/c_order", JsonRecord.new, top: 2);
      expect(page.rowCount, 5);
      expect(page.pageCount, 3);
      expect(page.recordsSize, 2);
      expect(page.hasMore, isTrue);
      expect(page.records.map((r) => r.id), [1, 2]);

      final all = await IdempiereClient().getAll(
          "/models/c_order", JsonRecord.new,
          pageSize: 2, orderBy: ["C_Order_ID"]);
      expect(all.map((r) => r.id), [1, 2, 3, 4, 5]);

      expect(await IdempiereClient().count("/models/c_order"), 5);
    });

    test("label and showlabel go in the query", () async {
      routes["GET /models/c_bpartner"] =
          (r) => jsonResponse({"records": [], "row-count": 0});
      await IdempiereClient().get("/models/c_bpartner", JsonRecord.new,
          label: "Name eq 'VIP'", showLabel: " ");
      final query = requests.single.url.query;
      expect(query, contains("label=Name+eq+%27VIP%27"));
      expect(query, endsWith("showlabel"));
    });

    test("getRecord and delete accept the UUID", () async {
      routes["GET /models/c_order/7b2c-uu"] =
          (r) => jsonResponse({"id": 1000, "uid": "7b2c-uu"});
      routes["DELETE /models/c_order/7b2c-uu"] = (r) => jsonResponse({});
      final record = await IdempiereClient()
          .getRecord("/models/c_order", "7b2c-uu", JsonRecord.new);
      expect(record!.id, 1000);
      expect(record.uid, "7b2c-uu");
      expect(
          await IdempiereClient().delete("/models/c_order", "7b2c-uu"), isTrue);
    });

    test("getProperty returns the value of the column", () async {
      routes["GET /models/c_order/10/DocumentNo"] =
          (r) => jsonResponse({"DocumentNo": "PO-1"});
      expect(
          await IdempiereClient()
              .getProperty("/models/c_order", 10, "DocumentNo"),
          "PO-1");
    });

    test("default headers go in every request", () async {
      IdempiereClient().configure(
          defaultHeaders:
              MigrationScriptHeaders.of("COF #1 - test", dictionary: true));
      routes["GET /models/ad_column"] = (r) => jsonResponse({"records": []});
      await IdempiereClient().get("/models/ad_column", JsonRecord.new);
      final headers = requests.single.headers;
      expect(headers["X-ID-LogMigrationScript"], "true");
      expect(headers["X-ID-MigrationScriptComment"], "COF #1 - test");
      expect(headers["X-ID-AdempiereSys"], "true");
      expect(headers["Authorization"], "Bearer token-1");
    });
  });

  group("dates", () {
    test("release 14: offsets and Z are instants", () {
      final parsed = IdempiereDateTime.parse("2026-12-21T10:00:00-03:00")!;
      expect(parsed.isUtc, isFalse);
      expect(parsed.toUtc(), DateTime.utc(2026, 12, 21, 13));
      expect(IdempiereDateTime.parse("2026-12-21T13:00:00Z")!.toUtc(),
          DateTime.utc(2026, 12, 21, 13));
      expect(IdempiereDateTime.format(DateTime.utc(2026, 12, 21, 13, 5, 9)),
          "2026-12-21T13:05:09Z");
      expect(
          IdempiereDateTime.format(DateTime.utc(2026, 1, 2, 3, 4, 5, 60),
              withMillis: true),
          "2026-01-02T03:04:05.060Z");
    });

    test("legacy: Z is the wall-clock time of the server", () {
      final parsed = IdempiereDateTime.parse("2026-12-21T10:00:00Z",
          mode: DateTimeMode.legacy)!;
      expect([parsed.isUtc, parsed.hour, parsed.minute], [false, 10, 0]);
      expect(
          IdempiereDateTime.format(DateTime(2026, 12, 21, 10),
              mode: DateTimeMode.legacy),
          "2026-12-21T10:00:00Z");
    });

    test("dates without time, null and invalid", () {
      expect(IdempiereDateTime.parse("2026-12-21"), DateTime(2026, 12, 21));
      expect(IdempiereDateTime.parse(null), isNull);
      expect(IdempiereDateTime.parse(""), isNull);
      expect(IdempiereDateTime.parse("x"), isNull);
      expect(
          IdempiereDateTime.formatDate(DateTime(2026, 3, 4, 23)), "2026-03-04");
    });
  });

  group("server version", () {
    test("404 on /health is a server before release 14", () async {
      expect(await IdempiereClient().detectDateTimeMode(), DateTimeMode.legacy);
      expect(IdempiereDateTime.mode, DateTimeMode.legacy);
      expect(requests.single.headers.containsKey("Authorization"), isFalse);
    });

    test("200 and 503 with the health JSON, and 401, are release 14", () async {
      for (final (status, body) in [
        (200, '{"status":"UP"}'),
        (503, '{"status":"DOWN","database":"DISCONNECTED"}'),
        (401, ""),
      ]) {
        IdempiereDateTime.mode = DateTimeMode.legacy;
        routes["GET /health"] = (r) => http.Response(body, status);
        expect(await IdempiereClient().detectDateTimeMode(),
            DateTimeMode.release14);
        expect(IdempiereDateTime.mode, DateTimeMode.release14);
      }
    });

    test("503 or 200 without the health JSON keeps the mode", () async {
      // Jetty answers 503 in HTML while an older server starts.
      for (final (status, body) in [
        (503, "<html><title>Error 503 Service Unavailable</title></html>"),
        (200, "<html>maintenance</html>"),
        (200, '{"other":1}'),
      ]) {
        IdempiereDateTime.mode = DateTimeMode.legacy;
        routes["GET /health"] = (r) => http.Response(body, status);
        await expectLater(IdempiereClient().detectDateTimeMode(),
            throwsA(isA<APIException>()));
        expect(IdempiereDateTime.mode, DateTimeMode.legacy);
      }
    });

    test("a proxy error keeps the mode", () async {
      IdempiereDateTime.mode = DateTimeMode.legacy;
      routes["GET /health"] = (r) => http.Response("bad gateway", 502);
      await expectLater(
          IdempiereClient().detectDateTimeMode(), throwsA(isA<APIException>()));
      expect(IdempiereDateTime.mode, DateTimeMode.legacy);
    });
  });

  group("batch", () {
    test("paths, references and answers", () async {
      routes["POST /batch"] = (r) => jsonResponse([
            {
              "status": "Created",
              "statusCode": 201,
              "body": {"id": 5}
            },
            {
              "status": "Created",
              "statusCode": 201,
              "body": {"id": 6}
            },
          ]);
      final results = await IdempiereClient().batch([
        const BatchRequest.post("/models/c_bpartner", {"Name": "Acme"},
            responseAlias: "bp"),
        BatchRequest.post("v1/models/c_bpartner_location",
            {"C_BPartner_ID": BatchRequest.ref("bp")}),
      ]);
      expect(results.map((r) => r.id), [5, 6]);
      final sent = jsonDecode(requests.single.body) as List;
      expect(sent[0]["path"], "v1/models/c_bpartner");
      expect(sent[0]["responseAlias"], "bp");
      expect(sent[1]["path"], "v1/models/c_bpartner_location");
      expect(sent[1]["body"]["C_BPartner_ID"], r"@bp$.id@");
      expect(requests.single.url.queryParameters["transaction"], "true");
    });

    test("a failed request throws BatchException", () async {
      routes["POST /batch"] = (r) => jsonResponse([
            {
              "status": "Created",
              "statusCode": 201,
              "body": {"id": 5}
            },
            {
              "status": "Bad Request",
              "statusCode": 400,
              "body": {"title": "Invalid", "detail": "Name is mandatory"}
            },
          ], 400);
      expect(
          () => IdempiereClient().batch(const [
                BatchRequest.post("/models/c_bpartner", {"Name": "A"}),
                BatchRequest.post("/models/c_bpartner", {}),
              ]),
          throwsA(isA<BatchException>()
              .having((e) => e.statusCode, "statusCode", 400)
              .having((e) => e.message, "message", contains("mandatory"))
              .having((e) => e.responses.length, "responses", 2)));
    });
  });

  group("attachments, archives and printing", () {
    test("add, list and read attachments", () async {
      routes["POST /models/c_order/10/attachments"] =
          (r) => jsonResponse({}, 201);
      routes["GET /models/c_order/10/attachments"] = (r) => jsonResponse({
            "attachments": [
              {"name": "a.txt", "contentType": "text/plain"}
            ]
          });
      routes["GET /models/c_order/10/attachments/a b.txt"] =
          (r) => http.Response.bytes([1, 2, 3], 200);

      await IdempiereClient().addAttachment(
          "/models/c_order", 10, "a.txt", utf8.encode("hello"),
          overwrite: true);
      final body = jsonDecode(requests.first.body);
      expect(body, {"name": "a.txt", "data": "aGVsbG8=", "overwrite": true});

      final list =
          await IdempiereClient().getAttachments("/models/c_order", 10);
      expect(list.single.name, "a.txt");
      expect(
          await IdempiereClient()
              .getAttachment("/models/c_order", 10, "a b.txt"),
          [1, 2, 3]);
    });

    test("archives and presigned link", () async {
      routes["GET /models/c_invoice/45/archives"] = (r) => jsonResponse({
            "archives": [
              {
                "id": 1000123,
                "name": "Invoice.pdf",
                "contentType": "application/pdf",
                "isReport": true,
                "created": "2026-06-19T09:00:00Z"
              }
            ]
          });
      routes["GET /models/c_invoice/45/archives/1000123"] = (r) =>
          jsonResponse({"url": "v1/models/c_invoice/45/archives/1000123?x=1"});

      final archives =
          await IdempiereClient().getArchives("/models/c_invoice", 45);
      expect(archives.single.id, 1000123);
      expect(archives.single.isReport, isTrue);
      final link = await IdempiereClient().getArchiveUrl(
          "/models/c_invoice", 45, 1000123,
          expiresIn: const Duration(minutes: 5));
      expect(link,
          "https://erp.example.com/api/v1/models/c_invoice/45/archives/1000123?x=1");
      expect(requests.last.url.queryParameters,
          {"presign": "true", "expiresInSeconds": "300"});
    });

    test("printRecord decodes the report", () async {
      routes["GET /models/c_order/10/print"] = (r) => jsonResponse({
            "isError": false,
            "reportFile": base64Encode([37, 80, 68, 70]),
            "reportFileName": "order.pdf",
            "reportFileLength": 4,
          });
      final summary = await IdempiereClient()
          .printRecord("/models/c_order", 10, reportType: "PDF");
      expect(summary.reportFileName, "order.pdf");
      expect(summary.reportBytes, [37, 80, 68, 70]);
      expect(requests.single.url.query, r"$report_type=PDF");
    });
  });

  group("uploads", () {
    test("uploadFile sends the parts with their hash and copies", () async {
      final bytes = List<int>.generate(10, (i) => i);
      routes["POST /uploads"] =
          (r) => jsonResponse({"uploadId": "up-1", "chunkSize": 4}, 201);
      routes["PUT /uploads/up-1/chunks/1"] = (r) => jsonResponse({});
      routes["PUT /uploads/up-1/chunks/2"] = (r) => jsonResponse({});
      routes["PUT /uploads/up-1/chunks/3"] =
          (r) => jsonResponse({"isLastChunk": true});
      routes["POST /uploads/up-1/copy"] =
          (r) => jsonResponse({"copyLocation": "ATTACHMENT"});
      routes["GET /uploads/up-1"] = (r) => jsonResponse({
            "uploadId": "up-1",
            "status": "COMPLETED",
            "uploadedChunks": [
              {"chunkOrder": 1},
              {"chunkOrder": 2},
              {"chunkOrder": 3}
            ]
          });

      final progress = <int>[];
      final info = await IdempiereClient().uploadFile(bytes, "f.bin",
          tableName: "C_Order",
          recordId: 10,
          onProgress: (sent, total) => progress.add(sent));

      expect(info.status, UploadStatus.completed);
      expect(progress, [4, 8, 10]);
      final init = jsonDecode(requests.first.body);
      expect(init["fileSize"], 10);
      expect(init["sha256"], sha256.convert(bytes).toString());
      expect(init["expiresInSeconds"], 86400);
      final chunk = requests[1];
      expect(chunk.bodyBytes, [0, 1, 2, 3]);
      expect(chunk.headers["X-Total-Chunks"], "3");
      expect(chunk.headers["X-Content-SHA256"],
          sha256.convert([0, 1, 2, 3]).toString());
      expect(chunk.headers["Content-type"], "application/octet-stream");
      expect(jsonDecode(requests[4].body), {
        "copyLocation": "ATTACHMENT",
        "tableName": "C_Order",
        "recordId": "10"
      });
    });
  });

  group("processes and windows", () {
    test("runJob and getJob", () async {
      routes["POST /processes/jobs/c_invoice-generate"] = (r) => jsonResponse(
          {"id": 99, "process": "c_invoice-generate", "processing": true});
      routes["GET /processes/jobs/99"] =
          (r) => jsonResponse({"id": 99, "processing": false});
      final job = await IdempiereClient().runJob("c_invoice-generate",
          params: {"DateInvoiced": "2026-12-21"},
          notification: JobNotification.notice);
      expect(job.id, 99);
      expect(job.processing, isTrue);
      expect(jsonDecode(requests.first.body),
          {"DateInvoiced": "2026-12-21", "notification-type": "N"});
      expect((await IdempiereClient().getJob(99)).processing, isFalse);
    });

    test("window dry run sends \$save=false", () async {
      routes["POST /windows/sales-order"] =
          (r) => jsonResponse({"id": 0, "DocumentNo": "<1000>"}, 200);
      await IdempiereClient().createWindowRecord(
          "sales-order", {"C_BPartner_ID": 117},
          save: false);
      expect(requests.single.url.query, r"$save=false");
    });

    test("child tab records use childtab-records", () async {
      routes["GET /windows/sales-order/tabs/order/10/order-line"] =
          (r) => jsonResponse({
                "childtab-records": [
                  {"id": 1},
                  {"id": 2}
                ]
              });
      final lines = await IdempiereClient()
          .get("/windows/sales-order/tabs/order/10/order-line", JsonRecord.new);
      expect(lines.length, 2);
    });
  });

  group("auth", () {
    test("login flow lists still read their own keys", () async {
      routes["GET /auth/organizations"] = (r) => jsonResponse({
            "organizations": [
              {"id": 0, "name": "*"},
              {"id": 11, "name": "HQ"}
            ]
          });
      routes["GET /auth/roles"] = (r) => jsonResponse({
            "roles": [
              {"id": 102, "name": "Admin"}
            ]
          });
      expect((await IdempiereClient().getOrganizations(11, 102)).length, 2);
      expect((await IdempiereClient().getRoles(11)).single.id, 102);
    });

    test("password reset is not authenticated", () async {
      routes["POST /auth/password-reset/request"] =
          (r) => jsonResponse({"summary": "sent"});
      routes["POST /auth/password-reset/verify"] =
          (r) => jsonResponse({"verifiedToken": "vt"});
      routes["POST /auth/password-reset/complete"] =
          (r) => jsonResponse({"summary": "changed"});

      expect(await IdempiereClient().requestPasswordReset("a@b.com"), "sent");
      final token =
          await IdempiereClient().verifyPasswordReset("a@b.com", "123456");
      expect(token, "vt");
      expect(await IdempiereClient().completePasswordReset(token, "N3w!"),
          "changed");
      for (final r in requests) {
        expect(r.headers.containsKey("Authorization"), isFalse);
      }
    });

    test("an invalid code is an APIException 400", () async {
      routes["POST /auth/password-reset/verify"] = (r) =>
          jsonResponse({"title": "Invalid", "detail": "Invalid code"}, 400);
      expect(
          () => IdempiereClient().verifyPasswordReset("a@b.com", "0"),
          throwsA(isA<APIException>()
              .having((e) => e.statusCode, "statusCode", 400)
              .having((e) => e.message, "message", "Invalid code")));
    });

    test("client language", () async {
      routes["GET /auth/language"] =
          (r) => jsonResponse({"AD_Language": "pt_BR"});
      expect(await IdempiereClient().getClientLanguage(11), "pt_BR");
      expect(requests.single.url.query, "client=11");
    });
  });

  group("system", () {
    test("menu of the role and health", () async {
      routes["GET /menutree/me"] = (r) => jsonResponse({"entries": []});
      routes["GET /health"] = (r) => jsonResponse({"status": "UP"});
      expect(await IdempiereClient().getMyMenu(), {"entries": []});
      expect((await IdempiereClient().health(checkDatabase: true))["status"],
          "UP");
      expect(requests.last.headers.containsKey("Authorization"), isFalse);
      expect(requests.last.url.query, "db=true");
    });

    test("workflow forward", () async {
      routes["PUT /workflow/forward/55"] = (r) => jsonResponse({"msg": "ok"});
      await IdempiereClient()
          .forwardWorkflowActivity(55, 100, message: "see this");
      expect(jsonDecode(requests.single.body),
          {"userTo": "100", "message": "see this"});
    });
  });
}
