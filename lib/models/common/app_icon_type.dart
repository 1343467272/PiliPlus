import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';

/// 可选的 App 图标（Android）。
///
/// 每个图标对应 AndroidManifest.xml 中一个 activity-alias，
/// 切换时启用 [androidAlias] 并禁用其他 alias。
enum AppIconType implements EnumWithLabel {
  bilibili(
    'B站官方图标',
    asset: Assets.logoBilibili,
    androidAlias: 'IconBilibili',
  ),
  piliPlus(
    'PiliPlus图标',
    asset: Assets.logoPiliPlus,
    androidAlias: 'IconPiliPlus',
  ),
  ;

  @override
  final String label;

  /// 设置页预览图。
  final String asset;

  /// AndroidManifest 中 activity-alias 的简单类名。
  final String androidAlias;

  const AppIconType(
    this.label, {
    required this.asset,
    required this.androidAlias,
  });
}
