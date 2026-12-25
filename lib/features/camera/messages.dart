import 'package:flutter/widgets.dart';

import '../../core/tr.dart';

/// A sentence for a camera failure code.
String failureText(BuildContext context, String code) => switch (code) {
  'permission' => context.tr(
    'Camera access was denied. Allow it in the system settings, then try again.',
    '카메라 권한이 거부되었습니다. 시스템 설정에서 허용한 뒤 다시 시도해 주세요.',
  ),
  'in_use' => context.tr(
    'Another app is using the camera. Close it, then try again.',
    '다른 앱이 카메라를 사용 중입니다. 그 앱을 닫고 다시 시도해 주세요.',
  ),
  'save_denied' => context.tr(
    'The photo was not saved. Allow adding photos in the system settings.',
    '사진을 저장하지 못했습니다. 시스템 설정에서 사진 추가를 허용해 주세요.',
  ),
  'save_failed' => context.tr(
    'The photo could not be saved. Check the free space on your device.',
    '사진을 저장하지 못했습니다. 저장 공간을 확인해 주세요.',
  ),
  'busy' => context.tr(
    'The previous photo is still being taken.',
    '이전 사진을 아직 찍는 중입니다.',
  ),
  _ => context.tr(
    'The camera could not complete that. Try again or choose another lens.',
    '카메라 작업을 마치지 못했습니다. 다시 시도하거나 다른 렌즈를 골라 주세요.',
  ),
};
