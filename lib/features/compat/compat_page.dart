import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import '../../core/tr.dart';
import '../../data/camera_controller.dart';

/// What each lens of this device reports it can do.
class CompatPage extends ConsumerWidget {
  const CompatPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lenses = ref.watch(cameraProvider.select((s) => s.lenses));
    final unsupported = context.tr('Not supported', '지원 안 함');
    String label(CompatField field) => switch (field) {
      CompatField.level => context.tr('Camera2 level', 'Camera2 수준'),
      CompatField.facing => context.tr('Facing', '방향'),
      CompatField.lens => context.tr('Lens', '렌즈'),
      CompatField.shutter => context.tr('Shutter', '셔터'),
      CompatField.iso => 'ISO',
      CompatField.focus => context.tr('Focus', '초점'),
      CompatField.kelvin => context.tr('White balance', '화이트밸런스'),
      CompatField.ev => context.tr('EV', '노출 보정'),
      CompatField.raw => 'RAW',
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Compatibility', '호환성')),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: context.tr('Copy', '복사'),
            onPressed: lenses.isEmpty
                ? null
                : () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final copied = context.tr('Copied', '복사했습니다');
                    await Clipboard.setData(
                      ClipboardData(
                        text: compatText(
                          lenses,
                          label: label,
                          unsupported: unsupported,
                        ),
                      ),
                    );
                    messenger.showSnackBar(SnackBar(content: Text(copied)));
                  },
          ),
        ],
      ),
      body: lenses.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr(
                    'No camera information yet. Open the camera first.',
                    '카메라 정보가 아직 없습니다. 먼저 카메라를 열어 주세요.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  dataRowMaxHeight: double.infinity,
                  columns: [
                    const DataColumn(label: Text('')),
                    for (final lens in lenses)
                      DataColumn(label: Text('ID ${lens.id}')),
                  ],
                  rows: [
                    for (final row in compatRows(lenses))
                      DataRow(
                        cells: [
                          DataCell(Text(label(row.label))),
                          for (final cell in row.cells)
                            DataCell(Text(cell ?? unsupported)),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
