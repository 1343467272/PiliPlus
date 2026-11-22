import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/app_icon_type.dart';
import 'package:PiliPlus/utils/app_icon_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class AppIconPage extends StatefulWidget {
  const AppIconPage({super.key});

  @override
  State<AppIconPage> createState() => _AppIconPageState();
}

class _AppIconPageState extends State<AppIconPage> {
  AppIconType _current = Pref.appIcon;
  bool _applying = false;

  Future<void> _select(AppIconType icon) async {
    if (_applying || icon == _current) {
      return;
    }
    setState(() => _applying = true);
    final success = await AppIconUtils.apply(icon);
    if (!mounted) {
      return;
    }
    if (success) {
      await GStorage.setting.put(SettingBoxKey.appIcon, icon.index);
      setState(() {
        _current = icon;
        _applying = false;
      });
      SmartDialog.showToast('设置成功');
    } else {
      setState(() => _applying = false);
      SmartDialog.showToast('设置失败，当前设备可能不支持');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(title: const Text('更换图标')),
      body: GridView.builder(
        padding:
            MediaQuery.viewPaddingOf(context) + const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 160,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 0.8,
        ),
        itemCount: AppIconType.values.length,
        itemBuilder: (context, index) {
          final icon = AppIconType.values[index];
          final selected = icon == _current;
          return InkWell(
            onTap: () => _select(icon),
            borderRadius: BorderRadius.circular(20),
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              width: 3,
                              color: selected
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.outlineVariant,
                            ),
                          ),
                          padding: const EdgeInsets.all(2),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.asset(
                              icon.asset,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                      if (selected)
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Icon(
                            Icons.check_circle,
                            size: 22,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  icon.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
