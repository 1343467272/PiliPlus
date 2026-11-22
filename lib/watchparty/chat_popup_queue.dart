import 'package:PiliPlus/watchparty/models.dart';

final class ChatPopupQueue {
  ChatPopupQueue({
    DateTime Function()? now,
    this.maxItems = 3,
    this.ttl = const Duration(seconds: 5),
  }) : _now = now ?? DateTime.now {
    if (maxItems < 1) throw ArgumentError.value(maxItems, 'maxItems');
  }

  final DateTime Function() _now;
  final int maxItems;
  final Duration ttl;
  final List<_Entry> _entries = [];
  final Set<String> _seenIds = {};

  List<ChatMessage> get items => [for (final entry in _entries) entry.message];

  bool add(ChatMessage message) {
    removeExpired();
    if (!_seenIds.add(message.id)) return false;
    _entries.add(_Entry(message, _now().add(ttl)));
    while (_entries.length > maxItems) {
      _entries.removeAt(0);
    }
    return true;
  }

  bool remove(String id) {
    final before = _entries.length;
    _entries.removeWhere((entry) => entry.message.id == id);
    return before != _entries.length;
  }

  List<String> removeExpired() {
    final now = _now();
    final removed = <String>[];
    _entries.removeWhere((entry) {
      if (entry.expiresAt.isAfter(now)) return false;
      removed.add(entry.message.id);
      return true;
    });
    return removed;
  }

  void clear() {
    _entries.clear();
    _seenIds.clear();
  }
}

final class _Entry {
  const _Entry(this.message, this.expiresAt);
  final ChatMessage message;
  final DateTime expiresAt;
}
