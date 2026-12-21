// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';

import 'package:idempiere_rest/src/api_exception.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';
import 'package:idempiere_rest/src/process_summary.dart';

/// An attachment of a record (`AD_Attachment` entry).
class Attachment {
  final String name;
  final String? contentType;

  const Attachment(this.name, {this.contentType});

  factory Attachment.fromJson(Map<String, dynamic> json) =>
      Attachment(json['name'].toString(),
          contentType: json['contentType']?.toString());
}

/// An archive of a record (`AD_Archive`), such as a printed document.
class Archive {
  final int id;
  final String? name, contentType;
  final bool isReport;
  final int? processId;
  final DateTime? created;
  final Map<String, dynamic> json;

  const Archive(this.id,
      {this.name,
      this.contentType,
      this.isReport = false,
      this.processId,
      this.created,
      this.json = const {}});

  factory Archive.fromJson(Map<String, dynamic> json) =>
      Archive(json['id'] is int ? json['id'] : int.parse('${json['id']}'),
          name: json['name']?.toString(),
          contentType: json['contentType']?.toString(),
          isReport: json['isReport'] == true,
          processId: json['processId'] is int ? json['processId'] : null,
          created: json['created'] == null
              ? null
              : DateTime.tryParse(json['created'].toString())?.toLocal(),
          json: json);
}

String _seg(Object value) => Uri.encodeComponent(value.toString());

/// Attachments, archives, printing and schema of the records of
/// `/models/{table}` and `/views/{view}`.
///
/// [endpoint] is the collection of the record, as in
/// [IdempiereClient.getRecord] (`/models/c_order`); `id` is the record id
/// (int) or UUID (String).
extension IdempiereRecordFilesApi on IdempiereClient {
  /// GET `{endpoint}/{id}/attachments`.
  Future<List<Attachment>> getAttachments(String endpoint, Object id,
      {Duration? timeout}) async {
    final json = await requestJson("GET", "$endpoint/${_seg(id)}/attachments",
        timeout: timeout);
    final list = json is Map ? json['attachments'] : null;
    if (list is! List) return const [];
    return [for (final a in list) Attachment.fromJson(Map.from(a))];
  }

  /// GET `{endpoint}/{id}/attachments/{fileName}`: the file content.
  Future<List<int>> getAttachment(String endpoint, Object id, String fileName,
      {Duration? timeout}) {
    return requestBytes(
        "GET", "$endpoint/${_seg(id)}/attachments/${_seg(fileName)}",
        timeout: timeout);
  }

  /// POST `{endpoint}/{id}/attachments`: adds the file [fileName] to the
  /// record. With [overwrite] false (default) an existing file of the same
  /// name gives `409`.
  Future<void> addAttachment(
      String endpoint, Object id, String fileName, List<int> bytes,
      {bool overwrite = false, Duration? timeout}) async {
    await requestJson("POST", "$endpoint/${_seg(id)}/attachments",
        body: {
          "name": fileName,
          "data": base64Encode(bytes),
          if (overwrite) "overwrite": true,
        },
        timeout: timeout);
  }

  /// DELETE `{endpoint}/{id}/attachments/{fileName}`: removes one file.
  Future<void> deleteAttachment(String endpoint, Object id, String fileName,
      {Duration? timeout}) async {
    await requestJson(
        "DELETE", "$endpoint/${_seg(id)}/attachments/${_seg(fileName)}",
        timeout: timeout);
  }

  /// DELETE `{endpoint}/{id}/attachments`: removes the whole attachment.
  Future<void> deleteAttachments(String endpoint, Object id,
      {Duration? timeout}) async {
    await requestJson("DELETE", "$endpoint/${_seg(id)}/attachments",
        timeout: timeout);
  }

  /// GET `{endpoint}/{id}/attachments/zip`: every file as one zip.
  Future<List<int>> getAttachmentsZip(String endpoint, Object id,
      {Duration? timeout}) {
    return requestBytes("GET", "$endpoint/${_seg(id)}/attachments/zip",
        timeout: timeout);
  }

  /// POST `{endpoint}/{id}/attachments/zip`: adds the files of a zip.
  Future<void> addAttachmentsZip(String endpoint, Object id, List<int> zip,
      {bool overwrite = false, Duration? timeout}) async {
    await requestJson("POST", "$endpoint/${_seg(id)}/attachments/zip",
        body: {"data": base64Encode(zip), if (overwrite) "overwrite": true},
        timeout: timeout);
  }

  /// GET `{endpoint}/{id}/archives` (release 14): archives of the record,
  /// most recent first.
  Future<List<Archive>> getArchives(String endpoint, Object id,
      {Duration? timeout}) async {
    final json = await requestJson("GET", "$endpoint/${_seg(id)}/archives",
        timeout: timeout);
    final list = json is Map ? json['archives'] : null;
    if (list is! List) return const [];
    return [for (final a in list) Archive.fromJson(Map.from(a))];
  }

  /// GET `{endpoint}/{id}/archives/{archiveId}` (release 14): the content.
  Future<List<int>> getArchive(String endpoint, Object id, int archiveId,
      {Duration? timeout}) {
    return requestBytes("GET", "$endpoint/${_seg(id)}/archives/$archiveId",
        timeout: timeout);
  }

  /// A presigned link to download an archive without authentication
  /// (release 14), valid for [expiresIn] (server default when null, capped by
  /// `REST_PRESIGNED_URL_MAX_EXPIRE_SECONDS`, 1 h by default). A relative
  /// link is made absolute with the base URL of the API.
  Future<String> getArchiveUrl(String endpoint, Object id, int archiveId,
      {Duration? expiresIn, Duration? timeout}) async {
    final json =
        await requestJson("GET", "$endpoint/${_seg(id)}/archives/$archiveId",
            query: {
              "presign": "true",
              if (expiresIn != null) "expiresInSeconds": expiresIn.inSeconds,
            },
            timeout: timeout);
    final link = json is Map ? json['url']?.toString() : null;
    if (link == null) {
      throw const APIException(
          "The server did not return a presigned URL", 200);
    }
    return absoluteUrl(link);
  }

  /// GET `{endpoint}/{id}/print`: prints the document of the record with its
  /// print format. [reportType] is `PDF` (default), `HTML`, `CSV` or `XLSX`;
  /// the file is in [ProcessSummary.reportBytes].
  Future<ProcessSummary> printRecord(String endpoint, Object id,
      {String? reportType, Duration? timeout}) async {
    final json = await requestJson("GET", "$endpoint/${_seg(id)}/print",
        query: {"\$report_type": reportType}, timeout: timeout);
    return ProcessSummary.fromJson(Map<String, dynamic>.from(json));
  }

  /// GET `{endpoint}/yaml`: the OpenAPI (YAML) schema of a table or view.
  Future<String> getYamlSchema(String endpoint, {Duration? timeout}) async {
    final response = await send("GET", "$endpoint/yaml",
        headers: {"Accept": "*/*"}, timeout: timeout);
    if (response.statusCode != 200) throw errorOf(response);
    return utf8.decode(response.bodyBytes);
  }

  /// GET `/models`: the tables available to the REST API.
  Future<List<Map<String, dynamic>>> getModels(
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson("GET", "/models",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// GET `/views`: the REST views (`REST_View`) available.
  Future<List<Map<String, dynamic>>> getViews(
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson("GET", "/views",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// [link] made absolute: a path such as `v1/uploads/...` is resolved
  /// against the base URL of the API.
  String absoluteUrl(String link) {
    if (link.startsWith("http://") || link.startsWith("https://")) return link;
    final base = Uri.parse(url(""));
    // The base URL ends in /v1 (or /api/v1): links start at that level.
    String path = base.path;
    if (path.endsWith("/")) path = path.substring(0, path.length - 1);
    if (link.startsWith("v1/") && path.endsWith("/v1")) {
      path = path.substring(0, path.length - 3);
    }
    final rel = link.startsWith("/") ? link.substring(1) : link;
    return "${base.scheme}://${base.authority}$path/$rel";
  }
}

/// The list of an answer: the answer itself, or the first list in it.
List<Map<String, dynamic>> listOf(dynamic json) {
  dynamic list = json;
  if (json is Map) {
    list = json.values.firstWhere((v) => v is List, orElse: () => const []);
  }
  if (list is! List) return const [];
  return [
    for (final item in list)
      if (item is Map) Map<String, dynamic>.from(item)
  ];
}
