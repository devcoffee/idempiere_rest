// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// A page of records with the pagination data of the answer, returned by
/// `IdempiereClient().getPage`.
class QueryResult<T> {
  /// The records of this page.
  final List<T> records;

  /// Total of records of the query (`row-count`).
  final int? rowCount;

  /// Number of pages (`page-count`).
  final int? pageCount;

  /// Records per page (`records-size`): `$top`, or `REST_MAX_RECORDS_SIZE`.
  final int? recordsSize;

  /// Records skipped before this page (`skip-records`).
  final int? skipRecords;

  /// Number of records of this page (`array-count`).
  final int? arrayCount;

  /// The whole JSON of the answer.
  final Map<String, dynamic> json;

  const QueryResult(this.records,
      {this.rowCount,
      this.pageCount,
      this.recordsSize,
      this.skipRecords,
      this.arrayCount,
      this.json = const {}});

  factory QueryResult.fromJson(Map<String, dynamic> json, List<T> records,
      {String? totalCount, String? pageCount}) {
    return QueryResult(records,
        rowCount: _int(json['row-count']) ?? _int(totalCount),
        pageCount: _int(json['page-count']) ?? _int(pageCount),
        recordsSize: _int(json['records-size']),
        skipRecords: _int(json['skip-records']),
        arrayCount: _int(json['array-count']),
        json: json);
  }

  /// Whether there are records after this page.
  bool get hasMore {
    final total = rowCount;
    if (total == null) return false;
    return (skipRecords ?? 0) + records.length < total;
  }

  static int? _int(Object? value) =>
      value is int ? value : int.tryParse('${value ?? ''}');
}
