// Copyright (c) 2023, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:idempiere_rest/src/model_base.dart';

/// Class that abstracts the response of [IdempiereClient.initSession] and [IdempiereClient.oneStepLogin]
/// This class holds all session information
class Session extends ModelBase {
  late String token, userName, password;
  late int clientId, roleId;
  String? language;

  /// Token to renew [token] without logging in again (see
  /// [IdempiereClient.refreshSession]). The server issues a new one on every
  /// refresh.
  String? refreshToken;
  int? userId, organizationId, warehouseId;
  bool _isOneStepLogin = false;
  static const String className = "SessionModel";

  Session(this.token, this.clientId, this.roleId,
      {this.organizationId, this.warehouseId, this.language})
      : super({});

  /// Restores a session saved with [toStorage], to be given to
  /// [IdempiereClient.restoreSession].
  factory Session.fromStorage(Map<String, dynamic> map) {
    return Session(map['token'], map['clientId'], map['roleId'],
        organizationId: map['organizationId'],
        warehouseId: map['warehouseId'],
        language: map['language'])
      ..userId = map['userId']
      ..refreshToken = map['refreshToken'];
  }

  /// What is needed to restore this session later (JSON-encodable), without
  /// the user name and password. Keep it in secure storage: the tokens give
  /// access to the account.
  Map<String, dynamic> toStorage() => {
        'token': token,
        'refreshToken': refreshToken,
        'clientId': clientId,
        'roleId': roleId,
        'organizationId': organizationId,
        'warehouseId': warehouseId,
        'userId': userId,
        'language': language,
      };

  Session.oneStepLogin(this.userName, this.password, this.clientId, this.roleId,
      {this.organizationId, this.warehouseId, this.language})
      : super({}) {
    _isOneStepLogin = true;
  }

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> parameters = {'clientId': clientId, 'roleId': roleId};

    if (organizationId != null) {
      parameters['organizationId'] = organizationId;
    }

    if (warehouseId != null) {
      parameters['warehouseId'] = warehouseId;
    }

    if (language != null) {
      parameters['language'] = language;
    }

    if (_isOneStepLogin) {
      return {
        'userName': userName,
        'password': password,
        'parameters': parameters
      };
    } else {
      return parameters;
    }
  }

  @override
  ModelBase fromJson(Map<String, dynamic> json) {
    throw UnimplementedError();
  }
}
