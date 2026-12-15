import 'dart:async';
import 'dart:convert';
import 'dart:io';

class CapsuleIpcPeer {
  CapsuleIpcPeer(this._socket);

  final Socket _socket;
  final _pending = <int, Completer<dynamic>>{};
  var _nextId = 1;
  Future<dynamic> Function(String method, dynamic arguments)? onMethod;
  void Function()? onClosed;

  static Future<CapsuleIpcPeer> connect(int port) async {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    return CapsuleIpcPeer(socket);
  }

  void listen() {
    utf8.decoder.bind(_socket).transform(const LineSplitter()).listen(
      (line) {
        if (line.isEmpty) return;
        final message = jsonDecode(line) as Map<String, dynamic>;
        final id = message['id'] as int;
        final method = message['method'] as String?;
        if (method == null) {
          final completer = _pending.remove(id);
          if (completer == null) return;
          final error = message['error'] as String?;
          if (error != null) {
            completer.completeError(StateError(error));
          } else {
            completer.complete(message['result']);
          }
          return;
        }
        unawaited(_respond(id, method, message['arguments']));
      },
      onDone: _handleClosed,
      onError: (_) => _handleClosed(),
      cancelOnError: true,
    );
  }

  Future<dynamic> invoke(String method, [dynamic arguments]) {
    final id = _nextId++;
    final completer = Completer<dynamic>();
    _pending[id] = completer;
    _send({'id': id, 'method': method, 'arguments': arguments});
    return completer.future.timeout(const Duration(seconds: 5), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('Capsule IPC timed out: $method');
    });
  }

  Future<void> _respond(int id, String method, dynamic arguments) async {
    try {
      final handler = onMethod;
      final result = handler == null ? null : await handler(method, arguments);
      _send({'id': id, 'result': result});
    } catch (error) {
      _send({'id': id, 'error': '$error'});
    }
  }

  void _send(Map<String, dynamic> message) {
    _socket.add(utf8.encode('${jsonEncode(message)}\n'));
  }

  void _handleClosed() {
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(StateError('Capsule IPC closed'));
      }
    }
    _pending.clear();
    onClosed?.call();
  }

  Future<void> close() async {
    await _socket.close();
  }
}
