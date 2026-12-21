// Copyright (c) 2023, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';

/// Class that abstracts the response of [IdempiereClient.runProcess], of
/// `runTask` and of the print end points (`printRecord`, `printWindowRecord`).
class ProcessSummary {
  int? adPinstanceId;
  String? process;
  String? summary;
  bool? isError;

  /// Base64 of the export file, if the process exported one.
  String? exportFile;
  String? exportFileName;
  int? exportFileLength;

  /// Base64 of the report (PDF, HTML, CSV, XLS...), if the process made one.
  String? reportFile;
  String? reportFileName;
  int? reportFileLength;
  String? nodeId;
  List<String>? logs;

  /// The whole JSON of the answer.
  Map<String, dynamic> json = const {};

  ProcessSummary.fromJson(Map<String, dynamic> json) {
    this.json = json;
    adPinstanceId = json['AD_PInstance_ID'];
    process = json['process'];
    summary = json['summary'];
    isError = json['isError'];
    exportFile = json['exportFile'];
    exportFileName = json['exportFileName'];
    exportFileLength = json['exportFileLength'];
    reportFile = json['reportFile'];
    reportFileName = json['reportFileName'];
    reportFileLength = json['reportFileLength'];
    nodeId = json['nodeId'];
    if (json['logs'] != null) {
      logs = List<String>.from(json['logs'].map((log) => log.toString()));
    }
  }

  /// The bytes of [reportFile] (decoded from base64), or null.
  List<int>? get reportBytes =>
      reportFile == null ? null : base64Decode(reportFile!);

  /// The bytes of [exportFile] (decoded from base64), or null.
  List<int>? get exportBytes =>
      exportFile == null ? null : base64Decode(exportFile!);
}
