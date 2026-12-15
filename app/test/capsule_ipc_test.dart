import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/desktop/capsule_ipc.dart';

void main() {
  test('胶囊独立进程 IPC 支持双向中文调用与返回值', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final serverPeerFuture = server.first.then(CapsuleIpcPeer.new);
    final client = await CapsuleIpcPeer.connect(server.port);
    final serverPeer = await serverPeerFuture;
    await server.close();

    serverPeer.onMethod = (method, arguments) async {
      if (method == 'quickAdd') return '已保存：$arguments';
      return null;
    };
    client.onMethod = (method, arguments) async {
      if (method == 'update') return arguments['pinned'] == true;
      return null;
    };
    serverPeer.listen();
    client.listen();

    expect(await client.invoke('quickAdd', '写周报'), '已保存：写周报');
    expect(await serverPeer.invoke('update', {'pinned': true}), isTrue);

    await client.close();
    await serverPeer.close();
  });
}
