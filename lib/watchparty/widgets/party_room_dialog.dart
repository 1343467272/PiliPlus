import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/watchparty/invite.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/service.dart';
import 'package:PiliPlus/watchparty/session.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showPartyRoomDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PartyRoomDialog(),
  );
}

/// Live room panel for the currently joined watch-party room.
class PartyRoomDialog extends StatefulWidget {
  const PartyRoomDialog({super.key});

  @override
  State<PartyRoomDialog> createState() => _PartyRoomDialogState();
}

class _PartyRoomDialogState extends State<PartyRoomDialog> {
  final WatchPartyService _service = WatchPartyService.instance;
  final TextEditingController _chat = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _service.addListener(_refresh);
  }

  @override
  void dispose() {
    _service.removeListener(_refresh);
    _chat.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Participant? get _self {
    for (final participant in _service.participants) {
      if (participant.id == _service.participantId) return participant;
    }
    return null;
  }

  String get _status {
    if (_service.isActiveController) {
      return _service.isHost ? '你是房主，正在同步播放' : '你正在同步播放';
    }
    if (_service.canControl) return '可以控制，当前由其他设备同步';
    return '正在跟随';
  }

  Future<void> _send() async {
    final text = _chat.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _service.sendChat(text);
      _chat.clear();
    } catch (error) {
      SmartDialog.showToast('发送失败：$error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _copyInvite() async {
    final server = _service.session?.api.server ?? '';
    final code = _service.roomCode;
    if (server.isEmpty || code.isEmpty) return;
    await Utils.copyText(buildPartyInvite(server: server, roomCode: code));
  }

  Future<void> _leave() async {
    await _service.disconnect();
    if (mounted) Get.back();
  }

  Future<void> _closeRoom() async {
    try {
      await _service.closeRoom();
    } catch (error) {
      SmartDialog.showToast('$error');
    }
    if (mounted) Get.back();
  }

  Future<void> _toggleMicrophone(bool value) async {
    try {
      await _service.setMicrophoneEnabled(value);
    } catch (error) {
      SmartDialog.showToast('$error');
    }
  }

  Future<void> _requestControl() async {
    try {
      await _service.requestPlaybackControl();
    } catch (error) {
      SmartDialog.showToast('$error');
    }
  }

  Future<void> _reclaimController() async {
    try {
      await _service.reclaimActiveController();
    } catch (error) {
      SmartDialog.showToast('$error');
    }
  }

  Future<void> _muteAll() async {
    try {
      await _service.moderateParticipant('mute_all');
    } catch (error) {
      SmartDialog.showToast('$error');
    }
  }

  Future<void> _showRemoteVolume(Participant member) async {
    var value = _service.remoteVolume(member.id);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final percent = (value * 100).round();
          return AlertDialog(
            title: Text('${member.nickname} 的语音音量'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$percent%', style: const TextStyle(fontSize: 24)),
                Slider(
                  value: value,
                  min: 0,
                  max: WatchPartySession.maxRemoteVolume,
                  divisions: 40,
                  label: '$percent%',
                  onChanged: (next) {
                    setDialogState(() => value = next);
                    _service.setRemoteVolume(member.id, next);
                  },
                ),
                const Text(
                  '拖动滑块调节该成员的语音音量（0% - 200%）',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setDialogState(() => value = 1);
                  _service.setRemoteVolume(member.id, 1);
                },
                child: const Text('重置'),
              ),
              FilledButton(onPressed: Get.back, child: const Text('完成')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _manage(String id, String action) async {
    try {
      if (action == 'grant') {
        await _service.grantPlaybackControl(id, true);
      } else if (action == 'revoke') {
        await _service.grantPlaybackControl(id, false);
      } else {
        await _service.moderateParticipant(action, participantId: id);
      }
    } catch (error) {
      SmartDialog.showToast('$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final width = size.width < 560 ? size.width - 48 : 460.0;
    final height = size.height < 780 ? size.height - 180 : 560.0;
    final room = _service.room;
    final participants = _service.participants;
    final messages = _service.messages;
    final micBlocked = _self?.micBlocked ?? false;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      title: Row(
        children: [
          const Text('一起看'),
          const Spacer(),
          if (room != null)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _copyInvite,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Text(
                      room.code,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.copy,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _status,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _copyInvite,
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('邀请链接'),
                ),
                OutlinedButton(
                  onPressed: micBlocked
                      ? null
                      : () => _toggleMicrophone(!_service.microphoneEnabled),
                  child: Text(
                    _service.microphoneEnabled ? '关闭麦克风' : '开启麦克风',
                  ),
                ),
                if (!_service.canControl)
                  OutlinedButton(
                    onPressed: _requestControl,
                    child: const Text('申请控制'),
                  ),
                if (_service.isHost && !_service.isActiveController)
                  OutlinedButton(
                    onPressed: _reclaimController,
                    child: const Text('收回同步'),
                  ),
                if (_service.isHost)
                  OutlinedButton(
                    onPressed: _muteAll,
                    child: const Text('全体静音'),
                  ),
              ],
            ),
            const Divider(height: 24),
            Text(
              '成员（${participants.length}）',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 120,
              child: ListView.builder(
                itemCount: participants.length,
                itemBuilder: (_, index) {
                  final member = participants[index];
                  final tags = <String>[
                    if (member.id == room?.hostId) '房主',
                    if (member.canControl) '可控制',
                    if (member.id == room?.controllerId) '同步中',
                  ];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: member.id == _service.participantId
                        ? null
                        : () => _showRemoteVolume(member),
                    leading: Icon(
                      _service.activeSpeakers.contains(member.id)
                          ? Icons.graphic_eq
                          : Icons.person_outline,
                    ),
                    title: Text(member.nickname),
                    subtitle: tags.isEmpty ? null : Text(tags.join(' · ')),
                    trailing:
                        _service.isHost &&
                            member.id != _service.participantId
                        ? PopupMenuButton<String>(
                            tooltip: '管理成员',
                            onSelected: (action) => _manage(member.id, action),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: member.canControl ? 'revoke' : 'grant',
                                child: Text(
                                  member.canControl ? '撤销播放控制' : '授予播放控制',
                                ),
                              ),
                              PopupMenuItem(
                                value: member.micBlocked
                                    ? 'allow_mic'
                                    : 'block_mic',
                                child: Text(
                                  member.micBlocked ? '允许开麦' : '禁止开麦',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'kick',
                                child: Text('踢出房间'),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
            const Divider(height: 24),
            Text('聊天', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Expanded(
              child: ListView.builder(
                itemCount: messages.length,
                itemBuilder: (_, index) {
                  final message = messages[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${message.nickname}  ',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(text: message.text),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _chat,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: '发送消息',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _leave, child: const Text('离开房间')),
        if (_service.isHost)
          TextButton(onPressed: _closeRoom, child: const Text('结束房间')),
        FilledButton(onPressed: Get.back, child: const Text('返回')),
      ],
    );
  }
}
