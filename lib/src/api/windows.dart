// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:idempiere_rest/src/api/record_files.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';
import 'package:idempiere_rest/src/process_summary.dart';

String _s(Object value) => Uri.encodeComponent(value.toString());

/// `/windows`: the records through the windows of the role, with their
/// callouts, defaults and validations, as in the web client.
///
/// [window] and [tab] are slugs of the names (`sales-order`, `order-line`).
/// On create/update, [save] false (release 14, "dry run") runs the callouts
/// and validations and returns the record without saving it.
extension IdempiereWindowsApi on IdempiereClient {
  /// GET `/windows`: the windows of the role.
  Future<List<Map<String, dynamic>>> getWindows(
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson("GET", "/windows",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// GET `/windows/{window}/tabs`.
  Future<List<Map<String, dynamic>>> getWindowTabs(String window,
      {Duration? timeout}) async {
    return listOf(await requestJson("GET", "/windows/${_s(window)}/tabs",
        timeout: timeout));
  }

  /// GET `/windows/{window}/tabs/{tab}/fields`.
  Future<List<Map<String, dynamic>>> getWindowTabFields(
      String window, String tab,
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson(
        "GET", "/windows/${_s(window)}/tabs/${_s(tab)}/fields",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// GET `/windows/{window}`: records of the first tab. [filter] is an
  /// OData `$filter` (release 14); [pageNo] starts at 1.
  Future<List<Map<String, dynamic>>> getWindowRecords(String window,
      {String? filter,
      String? sortColumn,
      int? pageNo,
      Duration? timeout}) async {
    return listOf(await requestJson("GET", "/windows/${_s(window)}",
        query: {
          "\$filter": filter,
          "\$sort_column": sortColumn,
          "\$page_no": pageNo,
        },
        timeout: timeout));
  }

  /// GET `/windows/{window}/{id}`.
  Future<Map<String, dynamic>> getWindowRecord(String window, int id,
      {String? expand, Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "GET", "/windows/${_s(window)}/$id",
        query: {"\$expand": expand}, timeout: timeout));
  }

  /// POST `/windows/{window}`: creates a record of the first tab.
  Future<Map<String, dynamic>> createWindowRecord(
      String window, Map<String, dynamic> values,
      {bool save = true, Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "POST", "/windows/${_s(window)}",
        query: {if (!save) "\$save": false}, body: values, timeout: timeout));
  }

  /// PUT `/windows/{window}/{id}`: updates a record of the first tab.
  Future<Map<String, dynamic>> updateWindowRecord(
      String window, int id, Map<String, dynamic> values,
      {bool save = true, Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "PUT", "/windows/${_s(window)}/$id",
        query: {if (!save) "\$save": false}, body: values, timeout: timeout));
  }

  /// DELETE `/windows/{window}/{id}`.
  Future<void> deleteWindowRecord(String window, int id,
      {Duration? timeout}) async {
    await requestJson("DELETE", "/windows/${_s(window)}/$id", timeout: timeout);
  }

  /// GET `/windows/{window}/tabs/{tab}/{id}`.
  Future<Map<String, dynamic>> getTabRecord(String window, String tab, int id,
      {Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "GET", "/windows/${_s(window)}/tabs/${_s(tab)}/$id",
        timeout: timeout));
  }

  /// PUT `/windows/{window}/tabs/{tab}/{id}`.
  Future<Map<String, dynamic>> updateTabRecord(
      String window, String tab, int id, Map<String, dynamic> values,
      {bool save = true, Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "PUT", "/windows/${_s(window)}/tabs/${_s(tab)}/$id",
        query: {if (!save) "\$save": false}, body: values, timeout: timeout));
  }

  /// DELETE `/windows/{window}/tabs/{tab}/{id}`.
  Future<void> deleteTabRecord(String window, String tab, int id,
      {Duration? timeout}) async {
    await requestJson("DELETE", "/windows/${_s(window)}/tabs/${_s(tab)}/$id",
        timeout: timeout);
  }

  /// GET `/windows/{window}/tabs/{tab}/{id}/{childTab}`: records of a child
  /// tab of the record [id] of [tab].
  Future<List<Map<String, dynamic>>> getChildTabRecords(
      String window, String tab, int id, String childTab,
      {String? filter,
      String? sortColumn,
      int? pageNo,
      Duration? timeout}) async {
    return listOf(await requestJson(
        "GET", "/windows/${_s(window)}/tabs/${_s(tab)}/$id/${_s(childTab)}",
        query: {
          "\$filter": filter,
          "\$sort_column": sortColumn,
          "\$page_no": pageNo,
        },
        timeout: timeout));
  }

  /// POST `/windows/{window}/tabs/{tab}/{id}/{childTab}`: creates a record
  /// in a child tab.
  Future<Map<String, dynamic>> createChildTabRecord(String window, String tab,
      int id, String childTab, Map<String, dynamic> values,
      {bool save = true, Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "POST", "/windows/${_s(window)}/tabs/${_s(tab)}/$id/${_s(childTab)}",
        query: {if (!save) "\$save": false}, body: values, timeout: timeout));
  }

  /// GET `/windows/{window}/{id}/print` or, with [tab],
  /// `/windows/{window}/tabs/{tab}/{id}/print`: prints the record.
  Future<ProcessSummary> printWindowRecord(String window, int id,
      {String? tab, Duration? timeout}) async {
    final path = tab == null
        ? "/windows/${_s(window)}/$id/print"
        : "/windows/${_s(window)}/tabs/${_s(tab)}/$id/print";
    return ProcessSummary.fromJson(Map<String, dynamic>.from(
        await requestJson("GET", path, timeout: timeout)));
  }
}
