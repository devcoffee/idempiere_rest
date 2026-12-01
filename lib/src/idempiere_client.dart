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
import 'package:idempiere_rest/src/expand_builder.dart';
import 'package:idempiere_rest/src/filter_builder.dart';
import 'package:idempiere_rest/src/login_response.dart';
import 'package:idempiere_rest/src/model_base.dart';
import 'package:idempiere_rest/src/organization_model.dart';
import 'package:idempiere_rest/src/process_summary.dart';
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
  ///   (default true).
  void configure(
      {Duration? connectTimeout,
      Duration? requestTimeout,
      http.Client? httpClient,
      bool? autoRefresh}) {
    if (requestTimeout != null) _requestTimeout = requestTimeout;
    if (autoRefresh != null) _autoRefresh = autoRefresh;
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

  String get _base {
    final base = _baseURL;
    if (base == null) {
      throw const IdempiereStateException(
          "Base URL not set: call IdempiereClient().setBaseUrl() first");
    }
    return base;
  }

  http.Client get _client => _http ??=
      IOClient(HttpClient()..connectionTimeout = _connectTimeout);

  _getRecordType(String endpoint) {
    if (endpoint.startsWith("/models/") || endpoint.startsWith("/views/")) {
      return "records";
    } else if (endpoint.startsWith("/windows/")) {
      return "window-records";
    } else if (endpoint.contains("/organizations")) {
      return "organizations";
    } else if (endpoint.contains("/roles")) {
      return "roles";
    } else if (endpoint.contains("/warehouses")) {
      return "warehouses";
    }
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
      bool showsql = false}) {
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
    return {..._jsonHeaders, "Authorization": "Bearer $bearer"};
  }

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
      Map<String, String> headers, String? body, Duration? timeout) async {
    final Duration limit = timeout ?? _requestTimeout;
    final abort = Completer<void>();
    final request = http.AbortableRequest(method, Uri.parse(url),
        abortTrigger: abort.future);
    request.headers.addAll(headers);
    if (body != null) request.bodyBytes = utf8.encode(body);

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
      {String? body, Duration? timeout, String? token}) async {
    final String? used = token ?? _session?.token;
    var response = await _sendOnce(
        method, url, _getReqHeaders(token: token), body, timeout);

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
    return _sendOnce(method, url, _getReqHeaders(), body, timeout);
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

    var response = await _sendOnce("POST", _base + endpoint, _jsonHeaders,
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
        "POST", _base + endpoint, _jsonHeaders, json.encode(params), timeout);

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
        _jsonHeaders,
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
    var response = await _sendOnce("POST", "$_base/auth/logout", _jsonHeaders,
        jsonEncode({"token": session.token}), timeout);
    if (response.statusCode != HttpStatus.ok) throw _error(response);
  }

  Future<List<T>> _get<T extends ModelBase>(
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
            showsql: showsql),
        token: token,
        timeout: timeout);

    List<T> records = [];

    if (response.statusCode == HttpStatus.ok) {
      final fromJson = _json(response);

      String recordType = _getRecordType(endpoint);

      final decodeList = fromJson[recordType];
      if (decodeList != null) {
        records = List.generate(decodeList.length, (index) {
          T record = constructor(decodeList[index]);
          return record;
        });
      }
    } else {
      throw _error(response);
    }

    return records;
  }

  /// Abstracts the Requesting PO Colletions request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Requesting_PO_Collections)
  /// [constructor] is a function that receives a json and return a object of
  /// the requested type [T] that extends [ModelBase]
  /// return List of [T] that extends [ModelBase]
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
      Duration? timeout}) async {
    return _get(endpoint, constructor,
        filter: filter,
        expand: expand,
        orderBy: orderBy,
        select: select,
        top: top,
        skip: skip,
        valRule: valRule,
        context: context,
        showsql: showsql,
        timeout: timeout);
  }

  /// Abstracts the Requesting an Individual PO by ID request in idempiere-rest API
  /// See (https://wiki.idempiere.org/en/REST_Web_Services#Requesting_an_Individual_PO_by_ID)
  /// [constructor] is a function that receives a json and return a object of
  /// the requested type [T] that extends [ModelBase]
  /// return [T] tjat extends [ModelBase]
  Future<T?> getRecord<T extends ModelBase>(
      String endpoint, int id, T Function(Map<String, dynamic>) constructor,
      {ExpandBuilder? expand, List<String>? select, Duration? timeout}) async {
    var response = await _send(
        "GET", _buildUrl("$endpoint/$id", expand: expand, select: select),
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
  Future<bool> delete(String endpoint, int id, {Duration? timeout}) async {
    var response =
        await _send("DELETE", "$_base$endpoint/$id", timeout: timeout);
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
  /// [params] is columnName:value to be passed to the process
  ///
  /// The process runs inside the request: give a long one its own [timeout].
  Future<ProcessSummary> runProcess(String endpoint,
      {Map<String, dynamic>? params, Duration? timeout}) async {
    var response = await _send("POST", _base + endpoint,
        body: jsonEncode(params), timeout: timeout);

    if (response.statusCode != HttpStatus.ok) {
      throw _error(response);
    } else {
      return ProcessSummary.fromJson(_json(response));
    }
  }
}
