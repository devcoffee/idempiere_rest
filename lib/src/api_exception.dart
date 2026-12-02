// Copyright (c) 2023, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// An exception used to indicate that a request was unsuccessful.
///
/// This shouldn't be captured by any code other than the [IdempiereClient]
class APIException implements Exception {
  /// `detail` of the error answered by the server (or its `title`); for an
  /// answer that is not JSON, `HTTP <status>` and the start of the body.
  final String message;
  final int statusCode;

  /// `title` and `type` of the error answered by the server, if any.
  final String? title, type;

  /// The response body as received.
  final String? body;

  const APIException(this.message, this.statusCode,
      {this.title, this.type, this.body});

  /// `401`: no token, or the token is invalid or expired.
  bool get isUnauthorized => statusCode == 401;

  /// The request may work if repeated later: `408`, `429`, `502`, `503` or
  /// `504` (rate limit, server or proxy unavailable). Not `500`: the server
  /// uses it for errors of the request itself, such as a record that cannot
  /// be saved.
  bool get isTransient => const {408, 429, 502, 503, 504}.contains(statusCode);

  @override
  String toString() {
    return "[$statusCode] - $message";
  }
}

/// Thrown when [IdempiereClient] is used before it can make the request: no
/// base URL (`setBaseUrl` not called) or no session (no login/restore).
class IdempiereStateException implements Exception {
  final String message;

  const IdempiereStateException(this.message);

  @override
  String toString() => message;
}
