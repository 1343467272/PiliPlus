import 'dart:async';

import 'package:PiliPlus/watchparty/chat_popup_queue.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/service.dart';
import 'package:material_ui/material_ui.dart';

/// Transient chat bubbles shown over the player while a room is joined.
class WatchPartyChatOverlay extends StatefulWidget {
  const WatchPartyChatOverlay({
    super.key,
    this.alignment = Alignment.topLeft,
  });

  final Alignment alignment;

  @override
  State<WatchPartyChatOverlay> createState() => _WatchPartyChatOverlayState();
}

class _WatchPartyChatOverlayState extends State<WatchPartyChatOverlay> {
  final WatchPartyService _service = WatchPartyService.instance;
  final ChatPopupQueue _queue = ChatPopupQueue(maxItems: 3);
  final Map<String, Timer> _timers = {};
  StreamSubscription<ChatMessage>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = _service.chatPopups.listen(_onMessage);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _queue.clear();
    super.dispose();
  }

  void _onMessage(ChatMessage message) {
    if (!mounted || !WatchPartyPrefs.chatPopups) return;
    if (!_queue.add(message)) return;
    setState(() {});
    _timers[message.id]?.cancel();
    _timers[message.id] = Timer(_queue.ttl, () {
      _queue.remove(message.id);
      _timers.remove(message.id)?.cancel();
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _queue.items;
    if (items.isEmpty || !_service.joined) return const SizedBox.shrink();
    return IgnorePointer(
      child: Align(
        alignment: widget.alignment,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final message in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  constraints: const BoxConstraints(maxWidth: 260),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${message.nickname}  ',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        TextSpan(
                          text: message.text,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
