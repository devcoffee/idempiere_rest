// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';

import 'package:idempiere_rest/src/api/record_files.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';

String _s(Object value) => Uri.encodeComponent(value.toString());

Map<String, dynamic> _map(dynamic json) =>
    json is Map ? Map<String, dynamic>.from(json) : <String, dynamic>{};

/// Headers that make the server write a migration script of the changes of
/// the request (release 14), as the "Log Migration Script" preference of
/// the web client. Give them to `IdempiereClient().configure(defaultHeaders:)`
/// or to one request (`send`/`requestJson`).
class MigrationScriptHeaders {
  MigrationScriptHeaders._();

  static const String logMigrationScript = "X-ID-LogMigrationScript";
  static const String comment = "X-ID-MigrationScriptComment";
  static const String adempiereSys = "X-ID-AdempiereSys";

  /// The headers: log the script with [comment] (e.g. `COF #12345 - ...`);
  /// [dictionary] marks the changes as System (centralized id).
  static Map<String, String> of(String comment, {bool dictionary = false}) => {
        logMigrationScript: "true",
        MigrationScriptHeaders.comment: comment,
        if (dictionary) adempiereSys: "true",
      };
}

/// The other end points of release 14: menu, status lines, charts,
/// references, info windows, forms, workflow, files, health, caches, server
/// jobs and cluster nodes. Answers are the JSON of the server.
extension IdempiereSystemApi on IdempiereClient {
  /// GET `/menutree/me` (release 14): the menu of the role of the session.
  Future<Map<String, dynamic>> getMyMenu({Duration? timeout}) async =>
      _map(await requestJson("GET", "/menutree/me", timeout: timeout));

  /// GET `/menutree/{id}`: a menu tree (`AD_Tree_ID` or UUID).
  Future<Map<String, dynamic>> getMenuTree(Object id,
          {Duration? timeout}) async =>
      _map(await requestJson("GET", "/menutree/${_s(id)}", timeout: timeout));

  /// GET `/health`: whether the server (and, with [checkDatabase], the
  /// database) is up. [key] when the server requires one. Not authenticated.
  Future<Map<String, dynamic>> health(
      {bool checkDatabase = false, String? key, Duration? timeout}) async {
    final response = await send("GET", "/health",
        query: {if (checkDatabase) "db": true, "key": key},
        authenticated: false,
        timeout: timeout);
    if (response.statusCode != 200) throw errorOf(response);
    return _map(decode(response));
  }

  /// GET `/statuslines`; [withMessages] includes the parsed message.
  Future<List<Map<String, dynamic>>> getStatusLines(
          {String? filter,
          bool withMessages = false,
          Duration? timeout}) async =>
      listOf(await requestJson("GET", "/statuslines",
          query: {"\$filter": filter, if (withMessages) "with_messages": true},
          timeout: timeout));

  /// GET `/statuslines/{id}`: the message of a status line.
  Future<Map<String, dynamic>> getStatusLine(Object id,
          {Duration? timeout}) async =>
      _map(
          await requestJson("GET", "/statuslines/${_s(id)}", timeout: timeout));

  /// GET `/charts/{id}?json`: a chart as JSON (with base64 image data).
  Future<Map<String, dynamic>> getChart(Object id,
          {int? width, int? height, Duration? timeout}) async =>
      _map(await requestJson("GET", "/charts/${_s(id)}",
          query: {"width": width, "height": height, "json": true},
          timeout: timeout));

  /// GET `/charts/{id}`: a chart as image (PNG).
  Future<List<int>> getChartImage(Object id,
          {int? width, int? height, Duration? timeout}) =>
      requestBytes("GET", "/charts/${_s(id)}",
          query: {"width": width, "height": height}, timeout: timeout);

  /// GET `/charts/{id}/data`: the data of a chart.
  Future<Map<String, dynamic>> getChartData(Object id,
          {Duration? timeout}) async =>
      _map(
          await requestJson("GET", "/charts/${_s(id)}/data", timeout: timeout));

  /// GET `/charts/data`: the data of several charts.
  Future<dynamic> getChartsData({String? filter, Duration? timeout}) =>
      requestJson("GET", "/charts/data",
          query: {"\$filter": filter}, timeout: timeout);

  /// GET `/reference/{id}`: a reference (id, UUID or name) and its values.
  Future<Map<String, dynamic>> getReference(Object id,
          {Duration? timeout}) async =>
      _map(await requestJson("GET", "/reference/${_s(id)}", timeout: timeout));

  /// GET `/infos`: the info windows of the role.
  Future<List<Map<String, dynamic>>> getInfoWindows(
          {String? filter, Duration? timeout}) async =>
      listOf(await requestJson("GET", "/infos",
          query: {"\$filter": filter}, timeout: timeout));

  /// GET `/infos/{slug}`: query through an info window. [parameters] are
  /// its query fields; [pageNo] starts at 0. The answer has the records
  /// (`infowindow-records`) and the pagination.
  Future<Map<String, dynamic>> getInfoWindowRecords(String slug,
          {Map<String, dynamic>? parameters,
          String? orderBy,
          int? pageNo,
          Duration? timeout}) async =>
      _map(await requestJson("GET", "/infos/${_s(slug)}",
          query: {
            "\$parameters": parameters == null ? null : jsonEncode(parameters),
            "\$orderby": orderBy,
            "\$page_no": pageNo,
          },
          timeout: timeout));

  /// GET `/infos/{slug}/columns`.
  Future<List<Map<String, dynamic>>> getInfoWindowColumns(String slug,
          {Duration? timeout}) async =>
      listOf(await requestJson("GET", "/infos/${_s(slug)}/columns",
          timeout: timeout));

  /// GET `/infos/{slug}/processes`.
  Future<List<Map<String, dynamic>>> getInfoWindowProcesses(String slug,
          {Duration? timeout}) async =>
      listOf(await requestJson("GET", "/infos/${_s(slug)}/processes",
          timeout: timeout));

  /// GET `/infos/{slug}/relateds`.
  Future<List<Map<String, dynamic>>> getInfoWindowRelateds(String slug,
          {Duration? timeout}) async =>
      listOf(await requestJson("GET", "/infos/${_s(slug)}/relateds",
          timeout: timeout));

  /// GET `/forms`: the forms of the role.
  Future<List<Map<String, dynamic>>> getForms(
          {String? filter, Duration? timeout}) async =>
      listOf(await requestJson("GET", "/forms",
          query: {"\$filter": filter}, timeout: timeout));

  /// GET `/workflow` or `/workflow/{userId}`: pending workflow activities.
  Future<List<Map<String, dynamic>>> getWorkflowActivities(
          {Object? userId, Duration? timeout}) async =>
      listOf(await requestJson(
          "GET", userId == null ? "/workflow" : "/workflow/${_s(userId)}",
          timeout: timeout));

  /// PUT `/workflow/approve/{id}`.
  Future<Map<String, dynamic>> approveWorkflowActivity(Object id,
          {String? message, Duration? timeout}) =>
      _workflow("approve", id, {"message": message}, timeout);

  /// PUT `/workflow/reject/{id}`.
  Future<Map<String, dynamic>> rejectWorkflowActivity(Object id,
          {String? message, Duration? timeout}) =>
      _workflow("reject", id, {"message": message}, timeout);

  /// PUT `/workflow/forward/{id}`: forwards to [userTo] (id or UUID).
  Future<Map<String, dynamic>> forwardWorkflowActivity(Object id, Object userTo,
          {String? message, Duration? timeout}) =>
      _workflow(
          "forward", id, {"userTo": "$userTo", "message": message}, timeout);

  /// PUT `/workflow/acknowledge/{id}`.
  Future<Map<String, dynamic>> acknowledgeWorkflowActivity(Object id,
          {String? message, Duration? timeout}) =>
      _workflow("acknowledge", id, {"message": message}, timeout);

  /// PUT `/workflow/setuserchoice/{id}`: answers the activity with [value].
  Future<Map<String, dynamic>> setWorkflowUserChoice(Object id, String value,
          {String? message, Duration? timeout}) =>
      _workflow(
          "setuserchoice", id, {"value": value, "message": message}, timeout);

  Future<Map<String, dynamic>> _workflow(String action, Object id,
      Map<String, String?> body, Duration? timeout) async {
    body.removeWhere((_, v) => v == null);
    return _map(await requestJson("PUT", "/workflow/$action/${_s(id)}",
        body: body, timeout: timeout));
  }

  /// GET `/files`: a file of the server (such as the report of a background
  /// job). [nodeId] when the file is in another node of the cluster.
  Future<List<int>> getServerFile(String fileName,
          {int? length, String? nodeId, Duration? timeout}) =>
      requestBytes("GET", "/files",
          query: {"fileName": fileName, "length": length, "node_id": nodeId},
          timeout: timeout);

  /// GET `/caches` (administrator).
  Future<List<Map<String, dynamic>>> getCaches(
          {String? tableName, String? name, Duration? timeout}) async =>
      listOf(await requestJson("GET", "/caches",
          query: {"table_name": tableName, "name": name}, timeout: timeout));

  /// DELETE `/caches` (administrator): resets the cache of [tableName]
  /// (of one [recordId]) or all of it.
  Future<dynamic> resetCache(
          {String? tableName, int? recordId, Duration? timeout}) =>
      requestJson("DELETE", "/caches",
          query: {"table_name": tableName, "record_id": recordId},
          timeout: timeout);

  /// GET `/servers` (administrator): the server jobs.
  Future<List<Map<String, dynamic>>> getServers({Duration? timeout}) async =>
      listOf(await requestJson("GET", "/servers", timeout: timeout));

  /// GET `/servers/{id}`.
  Future<Map<String, dynamic>> getServer(String id,
          {Duration? timeout}) async =>
      _map(await requestJson("GET", "/servers/${_s(id)}", timeout: timeout));

  /// GET `/servers/{id}/logs`.
  Future<List<Map<String, dynamic>>> getServerLogs(String id,
          {Duration? timeout}) async =>
      listOf(await requestJson("GET", "/servers/${_s(id)}/logs",
          timeout: timeout));

  /// POST `/servers/{id}/state`: starts a stopped job or stops a running one.
  Future<dynamic> toggleServer(String id, {Duration? timeout}) =>
      requestJson("POST", "/servers/${_s(id)}/state", timeout: timeout);

  /// POST `/servers/{id}/run`: runs a job now.
  Future<dynamic> runServer(String id, {Duration? timeout}) =>
      requestJson("POST", "/servers/${_s(id)}/run", timeout: timeout);

  /// POST `/servers/reload`: reloads every server job.
  Future<dynamic> reloadServers({Duration? timeout}) =>
      requestJson("POST", "/servers/reload", timeout: timeout);

  /// GET `/servers/schedulers/{id}`.
  Future<Map<String, dynamic>> getScheduler(Object id,
          {Duration? timeout}) async =>
      _map(await requestJson("GET", "/servers/schedulers/${_s(id)}",
          timeout: timeout));

  /// POST `/servers/schedulers/{id}`: creates the server job of a scheduler.
  Future<dynamic> addScheduler(Object id, {Duration? timeout}) =>
      requestJson("POST", "/servers/schedulers/${_s(id)}", timeout: timeout);

  /// DELETE `/servers/schedulers/{id}`: removes the server job of a scheduler.
  Future<dynamic> removeScheduler(Object id, {Duration? timeout}) =>
      requestJson("DELETE", "/servers/schedulers/${_s(id)}", timeout: timeout);

  /// GET `/nodes` (administrator): the nodes of the cluster.
  Future<List<Map<String, dynamic>>> getNodes({Duration? timeout}) async =>
      listOf(await requestJson("GET", "/nodes", timeout: timeout));

  /// GET `/nodes/{id}`.
  Future<Map<String, dynamic>> getNode(String id, {Duration? timeout}) async =>
      _map(await requestJson("GET", "/nodes/${_s(id)}", timeout: timeout));

  /// GET `/nodes/{id}/logs`: the log files of a node.
  Future<List<Map<String, dynamic>>> getNodeLogs(String id,
          {Duration? timeout}) async =>
      listOf(
          await requestJson("GET", "/nodes/${_s(id)}/logs", timeout: timeout));

  /// GET `/nodes/{id}/logs/file`: a log file of a node.
  Future<List<int>> getNodeLogFile(String id, String fileName,
          {Duration? timeout}) =>
      requestBytes("GET", "/nodes/${_s(id)}/logs/file",
          query: {"fileName": fileName}, timeout: timeout);

  /// DELETE `/nodes/{id}/logs`: removes the log files of a node.
  Future<dynamic> deleteNodeLogs(String id, {Duration? timeout}) =>
      requestJson("DELETE", "/nodes/${_s(id)}/logs", timeout: timeout);

  /// POST `/nodes/{id}/logs/rotate`.
  Future<dynamic> rotateNodeLogs(String id, {Duration? timeout}) =>
      requestJson("POST", "/nodes/${_s(id)}/logs/rotate", timeout: timeout);

  /// PUT `/nodes/{id}/logs/level/{level}` (SEVERE, WARNING, INFO, FINE...).
  Future<dynamic> setNodeLogLevel(String id, String level,
          {Duration? timeout}) =>
      requestJson("PUT", "/nodes/${_s(id)}/logs/level/${_s(level)}",
          timeout: timeout);
}
