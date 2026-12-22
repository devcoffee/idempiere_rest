// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:idempiere_rest/src/api_exception.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';
import 'package:idempiere_rest/src/model_base.dart';

/// One request of [IdempiereBatchApi.batch].
class BatchRequest {
  final String method;

  /// End point, as in the other methods (`/models/c_order`) or as the
  /// server expects it (`v1/models/c_order`).
  final String path;

  /// Body of the request (a map or list). Values may reference the answer
  /// of an earlier request with [ref], or the context with `@#AD_Org_ID@`.
  final Object? body;

  /// Name of this answer, for a later request to [ref] it (unique within
  /// the batch).
  final String? responseAlias;

  const BatchRequest(this.method, this.path, {this.body, this.responseAlias});

  const BatchRequest.get(String path, {String? responseAlias})
      : this("GET", path, responseAlias: responseAlias);

  const BatchRequest.post(String path, Object? body, {String? responseAlias})
      : this("POST", path, body: body, responseAlias: responseAlias);

  const BatchRequest.put(String path, Object? body, {String? responseAlias})
      : this("PUT", path, body: body, responseAlias: responseAlias);

  const BatchRequest.delete(String path) : this("DELETE", path);

  /// POST of [model] (its [ModelBase.toJson]) to [endpoint].
  factory BatchRequest.create(String endpoint, ModelBase model,
          {String? responseAlias}) =>
      BatchRequest.post(endpoint, model.toJson(), responseAlias: responseAlias);

  /// PUT of [model] to `{endpoint}/{model.id}`.
  factory BatchRequest.update(String endpoint, ModelBase model,
          {String? responseAlias}) =>
      BatchRequest.put("$endpoint/${model.id}", model.toJson(),
          responseAlias: responseAlias);

  /// A value taken from the answer of the request named [alias], by a
  /// JSONPath (RFC 9535) such as `$.id` or `$.Lines[0].C_OrderLine_ID`:
  /// `{"C_BPartner_ID": BatchRequest.ref("bp")}`. Only in [body].
  static String ref(String alias, [String jsonPath = r"$.id"]) =>
      "@$alias${jsonPath.startsWith(r"$") ? jsonPath : "\$.$jsonPath"}@";

  /// [path] as the server expects it: relative to `/api/`, starting with
  /// `v1/`.
  String get serverPath {
    String p = path;
    final api = p.indexOf("/api/");
    if (p.startsWith("http") && api >= 0) p = p.substring(api + 5);
    if (p.startsWith("/")) p = p.substring(1);
    if (!p.startsWith("v1/")) p = "v1/$p";
    return p;
  }

  Map<String, dynamic> toJson() => {
        "method": method.toUpperCase(),
        "path": serverPath,
        if (body != null) "body": body,
        if (responseAlias != null) "responseAlias": responseAlias,
      };
}

/// The answer of one [BatchRequest].
class BatchResponse {
  final String? status;
  final int statusCode;
  final dynamic body;

  const BatchResponse(this.statusCode, {this.status, this.body});

  factory BatchResponse.fromJson(Map<String, dynamic> json) => BatchResponse(
      json['statusCode'] is int
          ? json['statusCode']
          : int.tryParse('${json['statusCode']}') ?? 0,
      status: json['status']?.toString(),
      body: json['body']);

  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  /// `id` of the record in [body], if any.
  int? get id {
    final b = body;
    if (b is Map) {
      final v = b['id'];
      return v is int ? v : int.tryParse('${v ?? ''}');
    }
    return null;
  }
}

/// Thrown by [IdempiereBatchApi.batch] when a request of the batch fails.
/// In a transaction (default) nothing was saved; [responses] has the answer
/// of each request up to the failure.
class BatchException extends APIException {
  final List<BatchResponse> responses;

  const BatchException(super.message, super.statusCode, this.responses,
      {super.body});

  /// The first request that failed.
  BatchResponse? get failed {
    for (final r in responses) {
      if (!r.isSuccess) return r;
    }
    return null;
  }
}

/// POST `/batch`: several requests in one call.
extension IdempiereBatchApi on IdempiereClient {
  /// Sends [requests] in one call. With [transaction] (default) they are
  /// saved together or not at all. Throws [BatchException] when one fails.
  Future<List<BatchResponse>> batch(List<BatchRequest> requests,
      {bool transaction = true, Duration? timeout}) async {
    final response = await send("POST", "/batch",
        query: {"transaction": transaction},
        body: [for (final r in requests) r.toJson()],
        timeout: timeout);
    final decoded = response.statusCode == 200 || response.statusCode == 400
        ? _tryDecode(response)
        : null;
    if (decoded is List) {
      final results = [
        for (final item in decoded)
          if (item is Map)
            BatchResponse.fromJson(Map<String, dynamic>.from(item))
      ];
      final failed = results.where((r) => !r.isSuccess).firstOrNull;
      if (response.statusCode == 200 && failed == null) return results;
      final failedBody = failed?.body;
      final detail = failedBody is Map
          ? (failedBody['detail'] ?? failedBody['title'] ?? failedBody)
          : failedBody;
      throw BatchException(
          "Batch request ${failed == null ? '' : '${results.indexOf(failed) + 1} '}failed"
          "${failed == null ? '' : ' (${failed.statusCode})'}: ${detail ?? response.reasonPhrase}",
          failed?.statusCode ?? response.statusCode,
          results,
          body: response.body);
    }
    throw errorOf(response);
  }

  dynamic _tryDecode(response) {
    try {
      return decode(response);
    } on FormatException {
      return null;
    }
  }
}
