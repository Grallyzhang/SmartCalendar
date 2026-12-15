import 'dart:async';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

class DesktopShortcutService {
  Future<void> register({
    required void Function() onQuickAdd,
    required void Function() onSearch,
    required void Function() onCapsule,
  }) async {
    await hotKeyManager.unregisterAll();
    await hotKeyManager.register(
      HotKey(
        key: PhysicalKeyboardKey.keyA,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
        scope: HotKeyScope.system,
      ),
      keyDownHandler: (_) => onQuickAdd(),
    );
    await hotKeyManager.register(
      HotKey(
        key: PhysicalKeyboardKey.keyF,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
        scope: HotKeyScope.system,
      ),
      keyDownHandler: (_) => onSearch(),
    );
    await hotKeyManager.register(
      HotKey(
        key: PhysicalKeyboardKey.space,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
        scope: HotKeyScope.system,
      ),
      keyDownHandler: (_) => onCapsule(),
    );
  }

  Future<void> dispose() => hotKeyManager.unregisterAll();
}
