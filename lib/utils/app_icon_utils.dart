import 'dart:io';

import 'package:PiliPlus/models/common/app_icon_type.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';

/// 应用图标切换的平台封装（当前仅支持 Android）。
///
/// Android 通过启用对应的 activity-alias 实现，见 [PiliAndroidHelper.setAppIcon]。
abstract final class AppIconUtils {
  /// 当前平台是否支持切换应用图标。
  static bool get isSupported => Platform.isAndroid;

  /// 应用图标 [icon]，成功返回 true。
  static Future<bool> apply(AppIconType icon) {
    if (!Platform.isAndroid) {
      return Future.value(false);
    }
    try {
      return Future.value(PiliAndroidHelper.setAppIcon(icon.androidAlias));
    } catch (_) {
      // 调用失败时静默忽略，由调用方提示
      return Future.value(false);
    }
  }
}
