// Copyright (c) 2023, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:idempiere_rest/src/api_exception.dart';
import 'package:idempiere_rest/src/context_builder.dart';
import 'package:idempiere_rest/src/date_time.dart';
import 'package:idempiere_rest/src/expand_builder.dart';
import 'package:idempiere_rest/src/filter_builder.dart';
import 'package:idempiere_rest/src/login_response.dart';
import 'package:idempiere_rest/src/model_base.dart';
import 'package:idempiere_rest/src/organization_model.dart';
import 'package:idempiere_rest/src/process_summary.dart';
import 'package:idempiere_rest/src/query_result.dart';
import 'package:idempiere_rest/src/role_model.dart';
import 'package:idempiere_rest/src/session.dart';
import 'package:idempiere_rest/src/warehouse_model.dart';

/// The main class to do all requests to idempiere-rest API
/// developed following the singleton pattern, once logged in,
/// can be called in every part of the applications.
/// Once instanciated, [setBaseUrl] must be the first method called.
/// After that, [login] or [oneStepLogin] can be called, to retrieve the token.
/// This class holds all [Session] information.
///
/// Every request goes through one shared [http.Client] (connections are
/// reused) and is bounded by a timeout that aborts the request: see
/// [configure]. A `401` on an authenticated request is answered by one
/// [refreshSession] and one retry when the session has a refresh token.
class IdempiereClient {
  static final IdempiereClient _repository = IdempiereClient._internal();
  String? _baseURL;
  Session? _session;
  String? _firstToken;

  http.Client? _http;
  bool _ownsHttp = true;
  Duration _connectTimeout = const Duration(seconds: 15);
  Duration _requestTimeout = const Duration(seconds: 60);
  bool _autoRefresh = true;
  Future<Session>? _refreshing;
  Map<String, String> _defaultHeaders = const {};

  /// Called whenever the session is set or its tokens change ([initSession],
  /// [oneStepLogin], [restoreSession], [refreshSession]). Use it to persist
  /// [Session.toStorage]; the refresh token is rotated on every refresh.
  void Function(Session session)? onSessionChanged;

  factory IdempiereClient() {
    return _repository;
  }

  IdempiereClient._internal();

  setBaseUrl(String baseURL) {
    _baseURL = baseURL;
  }

  /// Whether [setBaseUrl] was called (false, for example, in a background
  /// isolate that never ran the app start-up).
  bool get isConfigured => _baseURL != null;

  /// The current session, or null before login/[restoreSession].
  Session? get session => _session;

  /// Whether there is a session to authenticate requests with.
  bool get hasSession => _session != null;

  /// Timeouts and transport of every request.
  ///
  /// - [connectTimeout]: time to open the connection (default 15 s);
  /// - [requestTimeout]: time for the whole request, from sending to the last
  ///   byte of the response (default 60 s). Each call may override it with its
  ///   own `timeout`. When it elapses the request is aborted and a
  ///   [TimeoutException] is thrown;
  /// - [httpClient]: a client to use instead of the default one;
  /// - [autoRefresh]: refresh the session and retry once on `401`
  ///   (default true);
  /// - [defaultHeaders]: headers sent on every request, such as the
  ///   migration script headers of [MigrationScriptHeaders] or an
  ///   `X-ID-*` header of an OIDC login. Replaces the previous ones; an
  ///   empty map removes them;
  /// - [dateTimeMode]: how `DateTime` columns are read and written by
  ///   [IdempiereDateTime] (default [DateTimeMode.release14]).
  void configure(
      {Duration? connectTimeout,
      Duration? requestTimeout,
      http.Client? httpClient,
      bool? autoRefresh,
      Map<String, String>? defaultHeaders,
      DateTimeMode? dateTimeMode}) {
    if (requestTimeout != null) _requestTimeout = requestTimeout;
    if (autoRefresh != null) _autoRefresh = autoRefresh;
    if (defaultHeaders != null) {
      _defaultHeaders = Map.unmodifiable(defaultHeaders);
    }
    if (dateTimeMode != null) IdempiereDateTime.mode = dateTimeMode;
    if (httpClient != null) {
      if (_ownsHttp) _http?.close();
      _http = httpClient;
      _ownsHttp = false;
    }
    if (connectTimeout != null && connectTimeout != _connectTimeout) {
      _connectTimeout = connectTimeout;
      if (_ownsHttp) {
        _http?.close();
        _http = null;
      }
    }
  }

  /// Headers sent on every request (see [configure]).
  Map<String, String> get defaultHeaders => _defaultHeaders;

  String get _base {
    final base = _baseURL;
    if (base == null) {
      throw const IdempiereStateException(
          "Base URL not set: call IdempiereClient().setBaseUrl() first");
    }
    return base;
  }

  http.Client get _client =>
      _http ??= IOClient(HttpClient()..connectionTimeout = _connectTimeout);

  String? _getRecordType(String endpoint) {
    if (endpoint.startsWith("/models/") || endpoint.startsWith("/views/")) {
      return "records";
    } else if (endpoint.startsWith("/windows/") &&
        endpoint.contains("/tabs/")) {
      return "childtab-records";
    } else if (endpoint.startsWith("/windows/")) {
      return "window-records";
    } else if (endpoint.startsWith("/infos/")) {
      return "infowindow-records";
    } else if (endpoint.contains("/organizations")) {
      return "organizations";
    } else if (endpoint.contains("/roles")) {
      return "roles";
    } else if (endpoint.contains("/warehouses")) {
      return "warehouses";
    }
    return null;
  }

  String _buildUrl(final String endpoint,
      {FilterBuilder? filter,
      ExpandBuilder? expand,
      List<String>? orderBy,
      List<String>? select,
      int? top,
      int? skip,
      Object? valRule,
      ContextBuilder? context,
      bool showsql = false,
      String? label,
      String? showLabel}) {
    StringBuffer newUrl = StringBuffer(_base + endpoint);
    bool hasQueryOptions = false;

    if (filter != null) {
      hasQueryOptions = true;
      newUrl.write("?${filter.build()}");
    }

    if (expand != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write(expand.build());
    }

    if (orderBy != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write("\$orderby=${orderBy.join(",")}");
    }

    if (select != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write("\$select=${select.join(",")}");
    }

    if (top != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write("\$top=$top");
    }

    if (skip != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write("\$skip=$skip");
    }

    if (valRule != null) {
      if (valRule is int || valRule is String) {
        if (hasQueryOptions) {
          newUrl.write("&");
        } else {
          hasQueryOptions = true;
          newUrl.write("?");
        }

        newUrl.write("\$valrule=$valRule");
      } else {
        print("valRule must be a int or String");
      }
    }

    if (context != null) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }
      newUrl.write(context.toString());
    }

    if (showsql) {
      if (hasQueryOptions) {
        newUrl.write("&");
      } else {
        hasQueryOptions = true;
        newUrl.write("?");
      }

      newUrl.write("showsql");
    }

    if (label != null) {
      newUrl.write(hasQueryOptions ? "&" : "?");
      hasQueryOptions = true;
      newUrl.write("label=${Uri.encodeQueryComponent(label)}");
    }

    if (showLabel != null) {
      newUrl.write(hasQueryOptions ? "&" : "?");
      hasQueryOptions = true;
      newUrl.write(showLabel.trim().isEmpty
          ? "showlabel"
          : "showlabel=${Uri.encodeQueryComponent(showLabel)}");
    }

    print(newUrl);

    return newUrl.toString();
  }

  static const Map<String, String> _jsonHeaders = {
    "Content-type": "application/json",
    "Accept": "application/json",
  };

  Map<String, String> _getReqHeaders({String? token}) {
    final String? bearer = token ?? _session?.token;
    if (bearer == null) {
      throw const IdempiereStateException(
          "Sessão Inválida, realize login para iniciar uma sessão!");
    }
    return {
      ..._jsonHeaders,
      ..._defaultHeaders,
      "Authorization": "Bearer $bearer"
    };
  }

  Map<String, String> get _publicHeaders =>
      {..._jsonHeaders, ..._defaultHeaders};

  dynamic _json(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  /// Builds the [APIException] of an unsuccessful [response]. The server
  /// answers business errors as JSON (`title`, `status`, `detail`), but the
  /// authentication filter answers `401` with an empty body and a proxy may
  /// answer HTML: the status code is always kept.
  APIException _error(http.Response response, {String prefix = ""}) {
    final String raw = utf8.decode(response.bodyBytes, allowMalformed: true);
    String? title, type, message;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        title = decoded['title']?.toString();
        type = decoded['type']?.toString();
        message = (decoded['detail'] ?? decoded['title'] ?? decoded['message'])
            ?.toString();
      }
    } on FormatException {
      // Not JSON: described below.
    }
    if (message == null || message.trim().isEmpty) {
      final text = raw
          .replaceAll(RegExp(r'<[^>]*>'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final reason = response.reasonPhrase ?? '';
      message = "HTTP ${response.statusCode}"
          "${reason.isEmpty ? '' : ' $reason'}"
          "${text.isEmpty ? '' : ': ${text.length > 200 ? text.substring(0, 200) : text}'}";
    }
    return APIException("$prefix$message", response.statusCode,
        title: title, type: type, body: raw);
  }

  /// Sends one request, aborting it after [timeout] (default: the
  /// `requestTimeout` of [configure]).
  Future<http.Response> _sendOnce(String method, String url,
      Map<String, String> headers, Object? body, Duration? timeout) async {
    final Duration limit = timeout ?? _requestTimeout;
    final abort = Completer<void>();
    final request = http.AbortableRequest(method, Uri.parse(url),
        abortTrigger: abort.future);
    request.headers.addAll(headers);
    if (body is String) {
      request.bodyBytes = utf8.encode(body);
    } else if (body is List<int>) {
      request.bodyBytes = body;
    }

    final Future<http.Response> response =
        _client.send(request).then(http.Response.fromStream);
    try {
      return await response.timeout(limit);
    } on TimeoutException {
      // Closes the socket; the late error of the aborted request is dropped.
      if (!abort.isCompleted) abort.complete();
      response.ignore();
      throw TimeoutException(
          "No response from $method ${request.url.path} in ${limit.inSeconds}s",
          limit);
    }
  }

  /// Sends an authenticated request. On `401`, if the session has a refresh
  /// token, refreshes it and retries once: the `401` comes from the
  /// authentication filter, before the request is processed, so repeating it
  /// (even a POST) is safe.
  Future<http.Response> _send(String method, String url,
      {Object? body,
      Duration? timeout,
      String? token,
      Map<String, String>? headers}) async {
    final String? used = token ?? _session?.token;
    Map<String, String> allHeaders({String? token}) =>
        {..._getReqHeaders(token: token), ...?headers};
    var response =
        await _sendOnce(method, url, allHeaders(token: token), body, timeout);

    if (response.statusCode != HttpStatus.unauthorized ||
        token != null ||
        !_autoRefresh) {
      return response;
    }
    // Another request may have refreshed the session meanwhile.
    if (_session?.token == used) {
      if (_session?.refreshToken == null) return response;
      try {
        await refreshSession(timeout: timeout);
      } on APIException {
        return response;
      }
    }
    return _sendOnce(method, url, allHeaders(), body, timeout);
  }

  void _setSession(Session session) {
    _session = session;
    onSessionChanged?.call(session);
  }

  void _readSessionResponse(Session session, http.Response response) {
    final json = _json(response);
    session.userId = json['userId'];
    session.language = json['language'];
    session.token = json['token'];
    session.refreshToken = json['refresh_token'];
  }

  /// Abstracts the One-step log-in request in idempiere-rest API
  /// See https://wiki.idempiere.org/en/REST_Web_Services#One-step_log-in
  /// [endpoint] normally /auth/tokens
  /// return [LoginResponse]
  Future<Session> oneStepLogin(String endpoint, String userName,
      String password, int clientId, int roleId,
      {int? organizationId,
      int? warehouseId,
      String? language,
      Duration? timeout}) async {
    final session = Session.oneStepLogin(userName, password, clientId, roleId,
        organizationId: organizationId,
        warehouseId: warehouseId,
        language: language);

    var response = await _sendOnce("POST", _base + endpoint, _publicHeaders,
        jsonEncode(session.toJson()), timeout);

    if (response.statusCode == HttpStatus.ok) {
      _readSessionResponse(session, response);
      _setSession(session);
      return session;
    } else {
      throw _error(response);
    }
  }

  /// Abstracts the Normal log-in request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Normal_log-in)
  /// [endpoint] normally /auth/tokens
  /// return [LoginResponse]
  Future<LoginResponse> login(String endpoint, String userName, String password,
      {Duration? timeout}) async {
    Map params = {
      "userName": userName,
      "password": password,
    };

    var response = await _sendOnce(
        "POST", _base + endpoint, _publicHeaders, json.encode(params), timeout);

    if (response.statusCode == HttpStatus.ok) {
      LoginResponse lResponse = LoginResponse(_json(response));
      _firstToken = lResponse.token;
      return lResponse;
    } else {
      throw _error(response);
    }
  }

  /// Abstracts the GET /auth/roles request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Normal_log-in)
  /// Must be call only after the [login] method call, in order to obtain [clientId]
  /// return List of [Role]
  Future<List<Role>> getRoles(int clientId) async {
    return await _get("/auth/roles?client=$clientId", (json) => Role(json),
        token: _firstToken);
  }

  /// Abstracts the GET /auth/organizations request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Normal_log-in)
  /// Must be call only after the [getRoles] method call, in order to obtain [roleId]
  /// return List of [Organization]
  Future<List<Organization>> getOrganizations(int clientId, int roleId) async {
    return await _get("/auth/organizations?client=$clientId&role=$roleId",
        (json) => Organization(json),
        token: _firstToken);
  }

  /// Abstracts the GET /auth/warehouses request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Normal_log-in)
  /// Must be call only after the [getOrganizations] method call, in order to obtain [roleId]
  /// return List of [Warehouse]
  Future<List<Warehouse>> getWarehouses(
      int clientId, int roleId, int organizationId) async {
    return await _get(
        "/auth/warehouses?client=$clientId&role=$roleId&organization=$organizationId",
        (json) => Warehouse(json),
        token: _firstToken);
  }

  /// GET /auth/language: the default language of the client (`AD_Language`,
  /// such as `pt_BR`), to offer it before [initSession]. Uses the token of
  /// [login], or of the session.
  Future<String?> getClientLanguage(int clientId, {Duration? timeout}) async {
    final token = _firstToken ?? _session?.token;
    final response = await _send(
        "GET", url("/auth/language", query: {"client": clientId}),
        token: token, timeout: timeout);
    if (response.statusCode != HttpStatus.ok) throw _error(response);
    return _json(response)?['AD_Language']?.toString();
  }

  /// POST /auth/password-reset/request (release 14): emails a one-time
  /// code to the account of [email] (e-mail or login). The answer is always
  /// the same, whether the account exists or not; `429` when asked too often.
  Future<String?> requestPasswordReset(String email,
      {String? language, Duration? timeout}) async {
    final json = await requestJson("POST", "/auth/password-reset/request",
        body: {"email": email, if (language != null) "language": language},
        authenticated: false,
        timeout: timeout);
    return json is Map ? json['summary']?.toString() : null;
  }

  /// POST /auth/password-reset/verify (release 14): checks the [code]
  /// received by e-mail and returns the short-lived token for
  /// [completePasswordReset]. `400` for an invalid or expired code.
  Future<String> verifyPasswordReset(String email, String code,
      {Duration? timeout}) async {
    final json = await requestJson("POST", "/auth/password-reset/verify",
        body: {"email": email, "code": code},
        authenticated: false,
        timeout: timeout);
    return json['verifiedToken'].toString();
  }

  /// POST /auth/password-reset/complete (release 14): sets the new
  /// password; the existing sessions of the account stop working. `400` when
  /// the token expired or the password breaks the password policy.
  Future<String?> completePasswordReset(
      String verifiedToken, String newPassword,
      {Duration? timeout}) async {
    final json = await requestJson("POST", "/auth/password-reset/complete",
        body: {"verifiedToken": verifiedToken, "newPassword": newPassword},
        authenticated: false,
        timeout: timeout);
    return json is Map ? json['summary']?.toString() : null;
  }

  /// GET /auth/jwk: the public signing key of the tokens (JWK), for an API
  /// gateway that validates them.
  Future<Map<String, dynamic>> getJwk({Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson("GET", "/auth/jwk",
        authenticated: false, timeout: timeout));
  }

  /// Abstracts the PUT /auth/tokens request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Normal_log-in)
  /// Must be call only after got [clientId] and [roleId]
  /// return [Session]
  ///
  /// The session only replaces the current one when the request succeeds.
  Future<Session> initSession(
      String endpoint, String token, int clientId, int roleId,
      {int? organizationId,
      int? warehouseId,
      String? language,
      Duration? timeout}) async {
    final session = Session(token, clientId, roleId,
        organizationId: organizationId,
        warehouseId: warehouseId,
        language: language);

    var response = await _sendOnce("PUT", _base + endpoint,
        _getReqHeaders(token: token), jsonEncode(session.toJson()), timeout);

    if (response.statusCode == HttpStatus.ok) {
      _readSessionResponse(session, response);
      _setSession(session);
      return session;
    } else {
      throw _error(response);
    }
  }

  /// Uses a session saved with [Session.toStorage] (see
  /// [Session.fromStorage]) instead of logging in again, for example after
  /// the app is restarted. If its token has expired, the first request
  /// refreshes it (see [refreshSession]).
  void restoreSession(Session session) => _setSession(session);

  /// Abstracts the POST /auth/refresh request in idempiere-rest API: trades
  /// the refresh token of the session for a new token and a new refresh token
  /// (the server rotates it on every use).
  ///
  /// Concurrent calls share one request. Throws [APIException] (`401`) when
  /// the refresh token is no longer valid: log in again.
  Future<Session> refreshSession({Duration? timeout}) {
    return _refreshing ??=
        _refresh(timeout).whenComplete(() => _refreshing = null);
  }

  Future<Session> _refresh(Duration? timeout) async {
    final Session? session = _session;
    final String? refreshToken = session?.refreshToken;
    if (session == null || refreshToken == null) {
      throw const IdempiereStateException(
          "No session with a refresh token: log in first");
    }

    var response = await _sendOnce(
        "POST",
        "$_base/auth/refresh",
        _publicHeaders,
        jsonEncode({
          "refresh_token": refreshToken,
          "clientId": session.clientId,
          if (session.userId != null) "userId": session.userId,
        }),
        timeout);

    if (response.statusCode == HttpStatus.ok) {
      final json = _json(response);
      session.token = json['token'];
      session.refreshToken = json['refresh_token'];
      if (identical(_session, session)) onSessionChanged?.call(session);
      return session;
    } else {
      // A refused refresh token will not work again.
      if (response.statusCode == HttpStatus.unauthorized) {
        session.refreshToken = null;
      }
      throw _error(response);
    }
  }

  /// Abstracts the POST /auth/logout request in idempiere-rest API and
  /// forgets the session, even if the request fails.
  Future<void> logout({Duration? timeout}) async {
    final Session? session = _session;
    _session = null;
    _firstToken = null;
    if (session == null) return;
    var response = await _sendOnce("POST", "$_base/auth/logout", _publicHeaders,
        jsonEncode({"token": session.token}), timeout);
    if (response.statusCode != HttpStatus.ok) throw _error(response);
  }

  Future<QueryResult<T>> _query<T extends ModelBase>(
      String endpoint, T Function(Map<String, dynamic>) constructor,
      {FilterBuilder? filter,
      ExpandBuilder? expand,
      List<String>? orderBy,
      List<String>? select,
      int? top,
      int? skip,
      Object? valRule,
      ContextBuilder? context,
      bool showsql = false,
      String? label,
      String? showLabel,
      String? token,
      Duration? timeout}) async {
    var response = await _send(
        "GET",
        _buildUrl(endpoint,
            expand: expand,
            select: select,
            filter: filter,
            orderBy: orderBy,
            top: top,
            skip: skip,
            valRule: valRule,
            context: context,
            showsql: showsql,
            label: label,
            showLabel: showLabel),
        token: token,
        timeout: timeout);

    if (response.statusCode != HttpStatus.ok) throw _error(response);

    final fromJson = _json(response);
    final String? recordType = _getRecordType(endpoint);
    dynamic decodeList = recordType == null ? null : fromJson[recordType];
    if (decodeList == null && fromJson is Map) {
      // Other collections: the first list of the answer.
      decodeList =
          fromJson.values.firstWhere((v) => v is List, orElse: () => null);
    } else if (decodeList == null && fromJson is List) {
      decodeList = fromJson;
    }
    final List<T> records = decodeList == null
        ? <T>[]
        : List<T>.generate(
            decodeList.length,
            (index) =>
                constructor(Map<String, dynamic>.from(decodeList[index])));
    return QueryResult<T>.fromJson(
        fromJson is Map<String, dynamic> ? fromJson : const <String, dynamic>{},
        records,
        totalCount: response.headers['x-row-count'],
        pageCount: response.headers['x-page-count']);
  }

  Future<List<T>> _get<T extends ModelBase>(
      String endpoint, T Function(Map<String, dynamic>) constructor,
      {String? token}) async {
    return (await _query(endpoint, constructor, token: token)).records;
  }

  /// Abstracts the Requesting PO Colletions request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Requesting_PO_Collections)
  /// [constructor] is a function that receives a json and return a object of
  /// the requested type [T] that extends [ModelBase]
  /// return List of [T] that extends [ModelBase]
  ///
  /// - [label]: only records with these AD_Label (release 14), e.g.
  ///   `"Name eq 'VIP'"`;
  /// - [showLabel]: also return the labels assigned to each record: `" "` for
  ///   the label objects, or a column list such as `"Name,Description"`.
  ///
  /// See [getPage] for the pagination data (`row-count`, `page-count`...)
  /// and [getAll] to read every page.
  Future<List<T>> get<T extends ModelBase>(
      String endpoint, T Function(Map<String, dynamic>) constructor,
      {FilterBuilder? filter,
      ExpandBuilder? expand,
      List<String>? orderBy,
      List<String>? select,
      int? top,
      int? skip,
      Object? valRule,
      ContextBuilder? context,
      bool showsql = false,
      String? label,
      String? showLabel,
      Duration? timeout}) async {
    return (await getPage(endpoint, constructor,
            filter: filter,
            expand: expand,
            orderBy: orderBy,
            select: select,
            top: top,
            skip: skip,
            valRule: valRule,
            context: context,
            showsql: showsql,
            label: label,
            showLabel: showLabel,
            timeout: timeout))
        .records;
  }

  /// Same as [get], keeping the pagination data of the answer: total of
  /// records ([QueryResult.rowCount]), pages, page size and skipped records.
  Future<QueryResult<T>> getPage<T extends ModelBase>(
      String endpoint, T Function(Map<String, dynamic>) constructor,
      {FilterBuilder? filter,
      ExpandBuilder? expand,
      List<String>? orderBy,
      List<String>? select,
      int? top,
      int? skip,
      Object? valRule,
      ContextBuilder? context,
      bool showsql = false,
      String? label,
      String? showLabel,
      Duration? timeout}) {
    return _query(endpoint, constructor,
        filter: filter,
        expand: expand,
        orderBy: orderBy,
        select: select,
        top: top,
        skip: skip,
        valRule: valRule,
        context: context,
        showsql: showsql,
        label: label,
        showLabel: showLabel,
        timeout: timeout);
  }

  /// Reads every record of the query, one page after another (the server
  /// answers at most `REST_MAX_RECORDS_SIZE` records, 100 by default, per
  /// request). [pageSize] sets `$top` of each request; [maxRecords] stops
  /// early. Give it an [orderBy] so the pages do not overlap.
  Future<List<T>> getAll<T extends ModelBase>(
      String endpoint, T Function(Map<String, dynamic>) constructor,
      {FilterBuilder? filter,
      ExpandBuilder? expand,
      List<String>? orderBy,
      List<String>? select,
      int? pageSize,
      int? maxRecords,
      Object? valRule,
      ContextBuilder? context,
      String? label,
      String? showLabel,
      Duration? timeout}) async {
    final List<T> all = [];
    while (maxRecords == null || all.length < maxRecords) {
      int? top = pageSize;
      if (maxRecords != null) {
        final left = maxRecords - all.length;
        top = top == null || top > left ? left : top;
      }
      final page = await _query(endpoint, constructor,
          filter: filter,
          expand: expand,
          orderBy: orderBy,
          select: select,
          top: top,
          skip: all.isEmpty ? null : all.length,
          valRule: valRule,
          context: context,
          label: label,
          showLabel: showLabel,
          timeout: timeout);
      all.addAll(page.records);
      if (page.records.isEmpty) break;
      final total = page.rowCount;
      if (total != null
          ? all.length >= total
          : (top != null && page.records.length < top)) {
        break;
      }
      if (total == null && top == null) break;
    }
    return all;
  }

  /// Number of records of the query (`row-count`), reading one record only.
  Future<int> count(String endpoint,
      {FilterBuilder? filter,
      Object? valRule,
      ContextBuilder? context,
      String? label,
      Duration? timeout}) async {
    final page = await _query(endpoint, (json) => JsonRecord(json),
        filter: filter,
        top: 1,
        valRule: valRule,
        context: context,
        label: label,
        timeout: timeout);
    return page.rowCount ?? page.records.length;
  }

  /// Abstracts the Requesting an Individual PO by ID request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Requesting_an_Individual_PO_by_ID)
  /// [constructor] is a function that receives a json and return a object of
  /// the requested type [T] that extends [ModelBase]
  /// return [T] tjat extends [ModelBase]
  ///
  /// [id] is the record id (int) or its UUID (String).
  Future<T?> getRecord<T extends ModelBase>(
      String endpoint, Object id, T Function(Map<String, dynamic>) constructor,
      {ExpandBuilder? expand,
      List<String>? select,
      bool showsql = false,
      String? showLabel,
      Duration? timeout}) async {
    var response = await _send(
        "GET",
        _buildUrl("$endpoint/${_segment(id)}",
            expand: expand,
            select: select,
            showsql: showsql,
            showLabel: showLabel),
        timeout: timeout);

    if (response.statusCode == HttpStatus.ok) {
      final fromJson = _json(response);
      if (fromJson == null) return null;
      T record = constructor(fromJson);
      return record;
    } else {
      throw _error(response);
    }
  }

  /// GET `{endpoint}/{id}/{columnName}`: the value of one column of a record
  /// (for `/models/` and `/views/`). [id] is the record id or UUID.
  Future<dynamic> getProperty(String endpoint, Object id, String columnName,
      {Duration? timeout}) async {
    final json = await requestJson(
        "GET", "$endpoint/${_segment(id)}/${_segment(columnName)}",
        timeout: timeout);
    if (json is Map && json.length == 1) return json.values.first;
    if (json is Map && json.containsKey(columnName)) return json[columnName];
    return json;
  }

  /// Abstracts the Create a PO request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Create_a_PO)
  /// return created [T] that extends [ModelBase] using the [ModelBase.fromJson] method
  /// of [model]
  Future<T> post<T extends ModelBase>(String endpoint, T model,
      {Duration? timeout}) async {
    var response = await _send("POST", _base + endpoint,
        body: jsonEncode(model.toJson()), timeout: timeout);

    if (response.statusCode != HttpStatus.created) {
      throw _error(response, prefix: "Erro ao criar: ");
    } else {
      T record = model.fromJson(_json(response)) as T;
      return record;
    }
  }

  /// Abstracts the Remove a PO request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Remove_a_PO)
  /// return true if po is deleted or throw [APIException]
  ///
  /// [id] is the record id (int) or its UUID (String).
  Future<bool> delete(String endpoint, Object id, {Duration? timeout}) async {
    var response = await _send("DELETE", "$_base$endpoint/${_segment(id)}",
        timeout: timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw _error(response, prefix: "Erro ao deletar: ");
    } else {
      return true;
    }
  }

  /// Abstracts the Update a PO request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Update_a_PO)
  /// return updated [T] that extends [ModelBase] using the [ModelBase.fromJson] method
  /// of [model]
  Future put<T extends ModelBase>(String endpoint, T model,
      {Duration? timeout}) async {
    var response = await _send("PUT", "$_base$endpoint/${model.id}",
        body: jsonEncode(model.toJson()), timeout: timeout);

    if (response.statusCode != HttpStatus.ok) {
      throw _error(response, prefix: "Erro ao atualizar: ");
    } else {
      T record = model.fromJson(_json(response)) as T;
      return record;
    }
  }

  /// Run a Process and retrieve the [ProcessSummary]
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Processses_api.2Fv1.2Fprocesses)
  /// [params] is columnName:value to be passed to the process, plus the
  /// predefined properties `record-id`, `table-id`, `model-name`,
  /// `report-type`, `is-summary` and `print-format-id`.
  ///
  /// The process runs inside the request: give a long one its own [timeout],
  /// or run it in background with `runJob`.
  Future<ProcessSummary> runProcess(String endpoint,
      {Map<String, dynamic>? params, Duration? timeout}) async {
    var response = await _send("POST", _base + endpoint,
        body: jsonEncode(params ?? const {}), timeout: timeout);

    if (response.statusCode != HttpStatus.ok) {
      throw _error(response);
    } else {
      return ProcessSummary.fromJson(_json(response));
    }
  }

  /// Finds out whether the server runs idempiere-rest release 14 and sets
  /// [IdempiereDateTime.mode] to match (unless [apply] is false).
  ///
  /// Asks GET `/health`, an end point that only exists from release 14 on:
  /// an older server answers `404` ([DateTimeMode.legacy]); release 14
  /// answers `200` or `503` with its JSON (`{"status": ...}`) or, when it
  /// requires a monitoring key, `401` ([DateTimeMode.release14]). Without an answer (no network, timeout) it
  /// throws and the mode is not changed: keep the last mode found (persist
  /// it) and try again later.
  Future<DateTimeMode> detectDateTimeMode(
      {bool apply = true, Duration? timeout}) async {
    final response =
        await send("GET", "/health", authenticated: false, timeout: timeout);
    final DateTimeMode mode;
    if (response.statusCode == HttpStatus.notFound) {
      mode = DateTimeMode.legacy;
    } else if (response.statusCode == HttpStatus.unauthorized ||
        (const {200, 503}.contains(response.statusCode) &&
            _isHealthBody(response.body))) {
      mode = DateTimeMode.release14;
    } else {
      // A proxy error (502, 504...) or a 503/200 that is not the health JSON
      // (Jetty while the server starts, a maintenance page) says nothing
      // about the version.
      throw _error(response);
    }
    if (apply) IdempiereDateTime.mode = mode;
    return mode;
  }

  /// The body of GET `/health` in release 14: `{"status": "UP", ...}`.
  static bool _isHealthBody(String body) {
    try {
      final json = jsonDecode(body);
      return json is Map && json.containsKey("status");
    } on FormatException {
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Generic requests: every end point of the API, including the ones that
  // have no dedicated method.
  // ---------------------------------------------------------------------

  static String _segment(Object value) => Uri.encodeComponent(value.toString());

  /// The URL of [endpoint] (relative to the base URL, such as
  /// `/models/c_order`, or absolute) with the [query] parameters encoded.
  /// A `null` value is left out; `true` is sent as `name` alone when
  /// [flagsWithoutValue] lists it.
  String url(String endpoint,
      {Map<String, Object?>? query, Set<String> flagsWithoutValue = const {}}) {
    final String full =
        endpoint.startsWith("http://") || endpoint.startsWith("https://")
            ? endpoint
            : _base + endpoint;
    final parts = <String>[];
    query?.forEach((name, value) {
      if (value == null) return;
      final key = Uri.encodeQueryComponent(name).replaceAll("%24", "\$");
      if (value == true && flagsWithoutValue.contains(name)) {
        parts.add(key);
      } else {
        final text = value is Iterable ? value.join(",") : value.toString();
        parts.add("$key=${Uri.encodeQueryComponent(text)}");
      }
    });
    if (parts.isEmpty) return full;
    return "$full${full.contains("?") ? "&" : "?"}${parts.join("&")}";
  }

  /// Sends any request to the API and returns the raw response, whatever
  /// its status: use it for an end point without a dedicated method.
  ///
  /// - [endpoint]: relative to the base URL (`/models/c_order`) or absolute;
  /// - [query]: query parameters (see [url]);
  /// - [body]: a `String`, bytes (`List<int>`) or anything [jsonEncode]
  ///   accepts;
  /// - [headers]: extra headers for this request (they override the
  ///   defaults, `Content-type` included);
  /// - [authenticated]: send the session token, refreshing it on `401`
  ///   (default true). The login and password reset end points are not
  ///   authenticated.
  Future<http.Response> send(String method, String endpoint,
      {Map<String, Object?>? query,
      Object? body,
      Map<String, String>? headers,
      bool authenticated = true,
      Set<String> flagsWithoutValue = const {},
      Duration? timeout}) {
    final String target =
        url(endpoint, query: query, flagsWithoutValue: flagsWithoutValue);
    final Object? payload = body == null || body is String || body is List<int>
        ? body
        : jsonEncode(body);
    if (authenticated) {
      return _send(method.toUpperCase(), target,
          body: payload, headers: headers, timeout: timeout);
    }
    return _sendOnce(method.toUpperCase(), target,
        {..._publicHeaders, ...?headers}, payload, timeout);
  }

  /// [send] that returns the JSON of the answer (null when the body is
  /// empty) and throws [APIException] when the status is not 2xx.
  Future<dynamic> requestJson(String method, String endpoint,
      {Map<String, Object?>? query,
      Object? body,
      Map<String, String>? headers,
      bool authenticated = true,
      Set<String> flagsWithoutValue = const {},
      Duration? timeout}) async {
    final response = await send(method, endpoint,
        query: query,
        body: body,
        headers: headers,
        authenticated: authenticated,
        flagsWithoutValue: flagsWithoutValue,
        timeout: timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _error(response);
    }
    if (response.bodyBytes.isEmpty) return null;
    return _json(response);
  }

  /// [send] that returns the bytes of the answer (a file, an attachment, a
  /// report) and throws [APIException] when the status is not 2xx.
  Future<List<int>> requestBytes(String method, String endpoint,
      {Map<String, Object?>? query,
      Map<String, String>? headers,
      bool authenticated = true,
      Duration? timeout}) async {
    final response = await send(method, endpoint,
        query: query,
        headers: {"Accept": "*/*", ...?headers},
        authenticated: authenticated,
        timeout: timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _error(response);
    }
    return response.bodyBytes;
  }

  /// The [APIException] of an unsuccessful [response] from [send].
  APIException errorOf(http.Response response) => _error(response);

  /// Decodes the JSON of a [response] from [send] (UTF-8).
  dynamic decode(http.Response response) =>
      response.bodyBytes.isEmpty ? null : _json(response);
}

/// A record read as a plain JSON map, for requests that do not need a model
/// class: `IdempiereClient().get("/models/c_order", JsonRecord.new)`.
class JsonRecord extends ModelBase {
  final Map<String, dynamic> json;

  JsonRecord(this.json) : super(json) {
    final value = json['id'];
    id = value is int ? value : int.tryParse('${value ?? ''}');
  }

  /// The value of [column] (`json[column]`).
  dynamic operator [](String column) => json[column];

  /// The UUID of the record (`uid`), when the server sends it.
  String? get uid => json['uid']?.toString();

  @override
  Map<String, dynamic> toJson() => Map.of(json)..remove('id');

  @override
  JsonRecord fromJson(Map<String, dynamic> json) => JsonRecord(json);
}
