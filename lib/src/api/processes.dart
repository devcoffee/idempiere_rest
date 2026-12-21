// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:idempiere_rest/src/api/record_files.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';
import 'package:idempiere_rest/src/process_summary.dart';

/// A process running in background (`AD_PInstance` with `IsRunAsJob`).
class ProcessJob {
  /// `AD_PInstance_ID`.
  final int id;
  final String? client, user, process, since;

  /// Whether the job is still running.
  final bool processing;
  final Map<String, dynamic> json;

  const ProcessJob(this.id,
      {this.client,
      this.user,
      this.process,
      this.since,
      this.processing = false,
      this.json = const {}});

  factory ProcessJob.fromJson(Map<String, dynamic> json) =>
      ProcessJob((json['id'] as num).toInt(),
          client: json['client']?.toString(),
          user: json['user']?.toString(),
          process: json['process']?.toString(),
          since: json['since']?.toString(),
          processing: json['processing'] == true,
          json: json);
}

/// How a background job tells the user it finished.
enum JobNotification {
  email('E'),
  notice('N'),
  emailAndNotice('B');

  final String value;
  const JobNotification(this.value);
}

/// `/processes` (definitions and background jobs) and `/tasks`.
///
/// [slug] is the slug of the process search key (`Value`), such as
/// `c_invoice-generate`; `IdempiereClient().runProcess("/processes/<slug>")`
/// runs it inside the request.
extension IdempiereProcessesApi on IdempiereClient {
  /// GET `/processes`: the processes the role can run.
  Future<List<Map<String, dynamic>>> getProcesses(
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson("GET", "/processes",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// GET `/processes/{slug}`: definition of a process and its parameters.
  Future<Map<String, dynamic>> getProcess(String slug,
      {Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "GET", "/processes/${Uri.encodeComponent(slug)}",
        timeout: timeout));
  }

  /// POST `/processes/jobs/{slug}`: runs the process in background and
  /// returns at once (`409` if it is already running with the same
  /// parameters). Follow it with [getJob]. [params] as in
  /// [IdempiereClient.runProcess].
  Future<ProcessJob> runJob(String slug,
      {Map<String, dynamic>? params,
      JobNotification? notification,
      Duration? timeout}) async {
    final json = await requestJson(
        "POST", "/processes/jobs/${Uri.encodeComponent(slug)}",
        body: {
          ...?params,
          if (notification != null) "notification-type": notification.value,
        },
        timeout: timeout);
    return ProcessJob.fromJson(Map<String, dynamic>.from(json));
  }

  /// GET `/processes/jobs`: the background jobs still running.
  Future<List<ProcessJob>> getJobs({Duration? timeout}) async {
    final json = await requestJson("GET", "/processes/jobs", timeout: timeout);
    return [for (final j in listOf(json)) ProcessJob.fromJson(j)];
  }

  /// GET `/processes/jobs/{id}`: a background job (`AD_PInstance_ID`).
  Future<ProcessJob> getJob(int id, {Duration? timeout}) async {
    return ProcessJob.fromJson(Map<String, dynamic>.from(
        await requestJson("GET", "/processes/jobs/$id", timeout: timeout)));
  }

  /// GET `/tasks`: the operating system tasks (`AD_Task`) of the role.
  Future<List<Map<String, dynamic>>> getTasks(
      {String? filter, Duration? timeout}) async {
    return listOf(await requestJson("GET", "/tasks",
        query: {"\$filter": filter}, timeout: timeout));
  }

  /// GET `/tasks/{slug}`: definition of a task.
  Future<Map<String, dynamic>> getTask(String slug, {Duration? timeout}) async {
    return Map<String, dynamic>.from(await requestJson(
        "GET", "/tasks/${Uri.encodeComponent(slug)}",
        timeout: timeout));
  }

  /// POST `/tasks/{slug}`: runs a task.
  Future<ProcessSummary> runTask(String slug,
      {Map<String, dynamic>? params, Duration? timeout}) async {
    return ProcessSummary.fromJson(Map<String, dynamic>.from(await requestJson(
        "POST", "/tasks/${Uri.encodeComponent(slug)}",
        body: params ?? const {}, timeout: timeout)));
  }
}
