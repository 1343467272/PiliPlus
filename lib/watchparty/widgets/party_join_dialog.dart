import 'package:PiliPlus/watchparty/invite.dart';
import 'package:PiliPlus/watchparty/models.dart';
import 'package:PiliPlus/watchparty/service.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Values chosen in [PartyJoinDialog].
final class PartyJoinRequest {
  const PartyJoinRequest({
    required this.server,
    required this.nickname,
    required this.roomCode,
    required this.create,
    required this.createKey,
  });

  final String server;
  final String nickname;
  final String roomCode;
  final bool create;
  final String createKey;
}

Future<PartyJoinRequest?> showPartyJoinDialog(
  BuildContext context, {
  PartyInvite? invite,
}) {
  return showDialog<PartyJoinRequest>(
    context: context,
    builder: (_) => PartyJoinDialog(invite: invite),
  );
}

class PartyJoinDialog extends StatefulWidget {
  const PartyJoinDialog({super.key, this.invite});

  final PartyInvite? invite;

  @override
  State<PartyJoinDialog> createState() => _PartyJoinDialogState();
}

class _PartyJoinDialogState extends State<PartyJoinDialog> {
  late final TextEditingController _server;
  late final TextEditingController _nickname;
  late final TextEditingController _roomCode;
  late final TextEditingController _createKey;
  String? _error;

  @override
  void initState() {
    super.initState();
    final invite = widget.invite;
    _server = TextEditingController(
      text: invite?.server ?? WatchPartyPrefs.server,
    );
    _nickname = TextEditingController(text: WatchPartyPrefs.nickname);
    _roomCode = TextEditingController(text: invite?.roomCode ?? '');
    _createKey = TextEditingController(text: WatchPartyPrefs.createKey);
  }

  @override
  void dispose() {
    _server.dispose();
    _nickname.dispose();
    _roomCode.dispose();
    _createKey.dispose();
    super.dispose();
  }

  void _submit(bool create) {
    final server = _server.text.trim();
    final nickname = _nickname.text.trim();
    final roomCode = normalizeRoomCode(_roomCode.text);
    final createKey = _createKey.text;
    String? error;
    if (server.isEmpty) {
      error = '请填写服务器地址';
    } else if (nickname.isEmpty || nickname.runes.length > 24) {
      error = '昵称须为 1 到 24 个字符';
    } else if (!create && !isValidRoomCode(roomCode)) {
      error = '请输入 6 位房间码';
    } else if (create && roomCode.isNotEmpty && !isValidRoomCode(roomCode)) {
      error = '房间码须为 6 位字母或数字';
    } else if (create && createKey.isEmpty) {
      error = '创建房间需要创建密钥';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    WatchPartyPrefs.server = server;
    WatchPartyPrefs.nickname = nickname;
    if (create) {
      WatchPartyPrefs.createKey = createKey;
    }
    Get.back(
      result: PartyJoinRequest(
        server: server,
        nickname: nickname,
        roomCode: roomCode,
        create: create,
        createKey: createKey,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('一起看'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _server,
                decoration: const InputDecoration(
                  labelText: '服务器地址（HTTPS 或私网 HTTP）',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nickname,
                maxLength: 24,
                decoration: const InputDecoration(labelText: '昵称'),
              ),
              TextField(
                controller: _roomCode,
                maxLength: 6,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: '6 位房间码（建房可选）',
                ),
              ),
              TextField(
                controller: _createKey,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '创建密钥（仅建房需要）',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
        OutlinedButton(
          onPressed: () => _submit(false),
          child: const Text('加入房间'),
        ),
        FilledButton(
          onPressed: () => _submit(true),
          child: const Text('创建房间'),
        ),
      ],
    );
  }
}
