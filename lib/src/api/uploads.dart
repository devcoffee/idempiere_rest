// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:crypto/crypto.dart';
import 'package:idempiere_rest/src/api/record_files.dart';
import 'package:idempiere_rest/src/idempiere_client.dart';

/// Where an upload is kept (`REST_UploadLocation`).
enum UploadLocation {
  archive('ARCHIVE'),
  attachment('ATTACHMENT'),
  image('IMAGE');

  final String value;
  const UploadLocation(this.value);
}

/// State of an upload (`REST_UploadStatus`).
enum UploadStatus {
  initiated,
  uploading,
  processing,
  completed,
  canceled,
  failed,
  unknown;

  static UploadStatus parse(Object? value) {
    final v = value?.toString().toUpperCase();
    return UploadStatus.values.firstWhere((s) => s.name.toUpperCase() == v,
        orElse: () => UploadStatus.unknown);
  }
}

/// Answer of [IdempiereUploadsApi.initUpload].
class UploadSession {
  final String uploadId;
  final int chunkSize;
  final String? expiresAt, presignedURL;

  const UploadSession(this.uploadId, this.chunkSize,
      {this.expiresAt, this.presignedURL});

  factory UploadSession.fromJson(Map<String, dynamic> json) => UploadSession(
      json['uploadId'].toString(), (json['chunkSize'] as num?)?.toInt() ?? 0,
      expiresAt: json['expiresAt']?.toString(),
      presignedURL: json['presignedURL']?.toString());
}

/// State of an upload ([IdempiereUploadsApi.getUpload]).
class UploadInfo {
  final String uploadId;
  final String? fileName;
  final int? fileSize, imageId, chunkSize, totalReceivedSize;
  final UploadStatus status;

  /// `chunkOrder` of the parts already received.
  final List<int> uploadedChunks;
  final String? presignedURL;
  final Map<String, dynamic> json;

  const UploadInfo(this.uploadId,
      {this.fileName,
      this.fileSize,
      this.imageId,
      this.chunkSize,
      this.totalReceivedSize,
      this.status = UploadStatus.unknown,
      this.uploadedChunks = const [],
      this.presignedURL,
      this.json = const {}});

  factory UploadInfo.fromJson(Map<String, dynamic> json) =>
      UploadInfo(json['uploadId'].toString(),
          fileName: json['fileName']?.toString(),
          fileSize: (json['fileSize'] as num?)?.toInt(),
          imageId: (json['imageId'] as num?)?.toInt(),
          chunkSize: (json['chunkSize'] as num?)?.toInt(),
          totalReceivedSize: (json['totalReceivedSize'] as num?)?.toInt(),
          status: UploadStatus.parse(json['status']),
          uploadedChunks: [
            for (final c in (json['uploadedChunks'] as List?) ?? const [])
              if (c is Map && c['chunkOrder'] is num)
                (c['chunkOrder'] as num).toInt()
          ],
          presignedURL: json['presignedURL']?.toString(),
          json: json);
}

/// Answer of [IdempiereUploadsApi.copyUpload].
class UploadCopy {
  final String? tableName, recordId, recordUU, fileName, contentType;
  final UploadLocation? copyLocation;
  final int? fileSize;
  final Map<String, dynamic> json;

  const UploadCopy(
      {this.tableName,
      this.recordId,
      this.recordUU,
      this.fileName,
      this.contentType,
      this.copyLocation,
      this.fileSize,
      this.json = const {}});

  factory UploadCopy.fromJson(Map<String, dynamic> json) => UploadCopy(
      tableName: json['tableName']?.toString(),
      recordId: json['recordId']?.toString(),
      recordUU: json['recordUU']?.toString(),
      fileName: json['fileName']?.toString(),
      contentType: json['contentType']?.toString(),
      copyLocation: UploadLocation.values
          .where((l) => l.value == json['copyLocation'])
          .firstOrNull,
      fileSize: (json['fileSize'] as num?)?.toInt(),
      json: json);
}

/// `/uploads` (release 14): upload of large files in parts, resumable, with
/// SHA-256 of each part and of the whole file.
extension IdempiereUploadsApi on IdempiereClient {
  /// POST `/uploads`: starts an upload. [sha256] is the hash of the whole
  /// file (lowercase hex); the session expires after [expiresIn] (24 h).
  Future<UploadSession> initUpload(
      {required String fileName,
      required int fileSize,
      String contentType = "application/octet-stream",
      int chunkSize = 1024 * 1024,
      String? sha256,
      UploadLocation location = UploadLocation.archive,
      Duration expiresIn = const Duration(hours: 24),
      Duration? timeout}) async {
    final json = await requestJson("POST", "/uploads",
        body: {
          "fileName": fileName,
          "contentType": contentType,
          "fileSize": fileSize,
          "chunkSize": chunkSize,
          if (sha256 != null) "sha256": sha256,
          "uploadLocation": location.value,
          "expiresInSeconds": expiresIn.inSeconds,
        },
        timeout: timeout);
    return UploadSession.fromJson(Map<String, dynamic>.from(json));
  }

  /// PUT `/uploads/{uploadId}/chunks/{chunkOrder}`: sends one part
  /// ([chunkOrder] starts at 1). The answer says whether it was the last.
  Future<Map<String, dynamic>> uploadChunk(
      String uploadId, int chunkOrder, int totalChunks, List<int> bytes,
      {Duration? timeout}) async {
    final json = await requestJson(
        "PUT", "/uploads/${Uri.encodeComponent(uploadId)}/chunks/$chunkOrder",
        body: bytes,
        headers: {
          "Content-type": "application/octet-stream",
          "X-Total-Chunks": "$totalChunks",
          "X-Content-SHA256": sha256.convert(bytes).toString(),
        },
        timeout: timeout);
    return json is Map ? Map<String, dynamic>.from(json) : const {};
  }

  /// GET `/uploads/{uploadId}`: state of an upload. With [presignFor], also
  /// a presigned link to it.
  Future<UploadInfo> getUpload(String uploadId,
      {Duration? presignFor, Duration? timeout}) async {
    final json = await requestJson(
        "GET", "/uploads/${Uri.encodeComponent(uploadId)}",
        query: {"expiresInSeconds": presignFor?.inSeconds}, timeout: timeout);
    return UploadInfo.fromJson(Map<String, dynamic>.from(json));
  }

  /// GET `/uploads`: the unfinished uploads of the user.
  Future<List<UploadInfo>> getPendingUploads({Duration? timeout}) async {
    final json = await requestJson("GET", "/uploads", timeout: timeout);
    return [for (final u in listOf(json)) UploadInfo.fromJson(u)];
  }

  /// DELETE `/uploads/{uploadId}`: cancels an upload and removes its parts.
  Future<void> cancelUpload(String uploadId, {Duration? timeout}) async {
    await requestJson("DELETE", "/uploads/${Uri.encodeComponent(uploadId)}",
        timeout: timeout);
  }

  /// GET `/uploads/{uploadId}/file`: the uploaded file.
  Future<List<int>> getUploadedFile(String uploadId, {Duration? timeout}) {
    return requestBytes("GET", "/uploads/${Uri.encodeComponent(uploadId)}/file",
        timeout: timeout);
  }

  /// POST `/uploads/{uploadId}/copy`: copies the uploaded file to an
  /// attachment, image or archive of the record [recordId] (id or UUID) of
  /// [tableName].
  Future<UploadCopy> copyUpload(String uploadId,
      {required UploadLocation location,
      String? tableName,
      Object? recordId,
      Duration? timeout}) async {
    final json = await requestJson(
        "POST", "/uploads/${Uri.encodeComponent(uploadId)}/copy",
        body: {
          "copyLocation": location.value,
          if (tableName != null) "tableName": tableName,
          if (recordId != null) "recordId": recordId.toString(),
        },
        timeout: timeout);
    return UploadCopy.fromJson(Map<String, dynamic>.from(json));
  }

  /// Uploads [bytes] in parts of [chunkSize] and returns the final state.
  /// With [tableName] and [recordId], copies the file to the record as
  /// [copyTo] (an attachment by default). [onProgress] receives the bytes
  /// sent and the total. Parts already received ([resumeUploadId]) are not
  /// sent again.
  Future<UploadInfo> uploadFile(List<int> bytes, String fileName,
      {String contentType = "application/octet-stream",
      int chunkSize = 1024 * 1024,
      UploadLocation location = UploadLocation.archive,
      String? tableName,
      Object? recordId,
      UploadLocation copyTo = UploadLocation.attachment,
      String? resumeUploadId,
      void Function(int sent, int total)? onProgress,
      Duration? timeout}) async {
    if (chunkSize <= 0) throw ArgumentError.value(chunkSize, "chunkSize");
    String uploadId;
    Set<int> done = {};
    int size = chunkSize;
    if (resumeUploadId != null) {
      final info = await getUpload(resumeUploadId, timeout: timeout);
      uploadId = info.uploadId;
      done = info.uploadedChunks.toSet();
      size = info.chunkSize ?? chunkSize;
    } else {
      final session = await initUpload(
          fileName: fileName,
          fileSize: bytes.length,
          contentType: contentType,
          chunkSize: chunkSize,
          sha256: sha256.convert(bytes).toString(),
          location: location,
          timeout: timeout);
      uploadId = session.uploadId;
      if (session.chunkSize > 0) size = session.chunkSize;
    }
    final total = bytes.isEmpty ? 1 : (bytes.length + size - 1) ~/ size;
    for (int order = 1; order <= total; order++) {
      final start = (order - 1) * size;
      final end = start + size > bytes.length ? bytes.length : start + size;
      if (!done.contains(order)) {
        await uploadChunk(uploadId, order, total, bytes.sublist(start, end),
            timeout: timeout);
      }
      onProgress?.call(end, bytes.length);
    }
    if (tableName != null && recordId != null) {
      await copyUpload(uploadId,
          location: copyTo,
          tableName: tableName,
          recordId: recordId,
          timeout: timeout);
    }
    return getUpload(uploadId, timeout: timeout);
  }
}
