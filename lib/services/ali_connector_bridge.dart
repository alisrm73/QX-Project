import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';

/// IPC client for the separately installed Ali Connector Android app.
class AliConnectorBridge {
  AliConnectorBridge._();
  static final AliConnectorBridge instance = AliConnectorBridge._();
  static const _methods = MethodChannel('qx/ali_connector');
  static const _events = EventChannel('qx/ali_connector/events');

  Stream<Map<String, dynamic>> get events => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => Map<String, dynamic>.from(event as Map));

  Future<bool> connect() async =>
      await _methods.invokeMethod<bool>('connect') ?? false;

  Future<void> disconnect() => _methods.invokeMethod<void>('disconnect');

  Future<bool> get isConnected async =>
      await _methods.invokeMethod<bool>('isConnected') ?? false;

  Future<String> executeTool({
    required String connectorId,
    required String operationId,
    Map<String, dynamic> input = const {},
  }) async {
    final json = jsonEncode(input);
    if (utf8.encode(json).length > 512 * 1024) {
      throw ArgumentError('Tool input exceeds the IPC size limit');
    }
    final result = await _methods.invokeMethod<String>('executeTool', {
      'connectorId': connectorId,
      'operationId': operationId,
      'inputJson': json,
    });
    if (result == null) throw StateError('Ali Connector returned no result');
    return result;
  }

  Future<void> resolveApproval({
    required String requestId,
    required bool approved,
  }) =>
      _methods.invokeMethod<void>('resolveApproval', {
        'requestId': requestId,
        'approved': approved,
      });
}
