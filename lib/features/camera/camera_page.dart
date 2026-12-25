import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import '../../app.dart';
import '../../core/tr.dart';
import '../../data/camera_controller.dart';
import '../../data/prefs.dart';
import '../compat/compat_page.dart';
import '../settings/settings_page.dart';
import 'controls.dart';
import 'messages.dart';
import 'preview.dart';

class CameraPage extends ConsumerStatefulWidget {
  const CameraPage({super.key});

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends ConsumerState<CameraPage>
    with WidgetsBindingObserver, RouteAware {
  late final CameraController _camera = ref.read(cameraProvider.notifier);
  StreamSubscription<ShotResult>? _shots;
  bool _covered = false;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addObserver(this);
    _shots = _camera.shots.stream.listen(_onShot);
    WidgetsBinding.instance.addPostFrameCallback((_) => _camera.start());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)! as PageRoute<void>);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _shots?.cancel();
    super.dispose();
  }

  @override
  void didPushNext() {
    _covered = true;
    _camera.stop();
  }

  @override
  void didPopNext() {
    _covered = false;
    _camera.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    // Permission dialogs only make the app inactive, which is ignored here.
    if (lifecycle == AppLifecycleState.paused && !_paused) {
      _paused = true;
      _camera.stop();
    } else if (lifecycle == AppLifecycleState.resumed && _paused) {
      _paused = false;
      if (!_covered) _camera.start();
    }
  }

  void _onShot(ShotResult shot) {
    if (!mounted) return;
    final text = shot.failure == null
        ? context.tr('Saved ${shot.name}', '저장함 ${shot.name}')
        : failureText(context, shot.failure!);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    // Metering arrives twice a second and only the controls show it.
    ref.watch(
      cameraProvider.select(
        (s) => (s.lenses, s.session, s.failure, s.capturing, s.countdown),
      ),
    );
    final state = ref.read(cameraProvider);
    final prefs = ref.watch(prefsProvider);
    final change = ref.read(prefsProvider.notifier).change;
    Widget toggle(IconData icon, String label, bool on, Prefs next) =>
        IconButton(
          icon: Icon(icon),
          tooltip: label,
          isSelected: on,
          style: on
              ? IconButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                )
              : null,
          onPressed: () => change(next),
        );
    final session = state.session;
    return Scaffold(
      appBar: AppBar(
        actions: [
          toggle(
            Icons.grid_3x3,
            context.tr('Grid', '격자'),
            prefs.grid,
            prefs.copyWith(grid: !prefs.grid),
          ),
          toggle(
            Icons.straighten,
            context.tr('Level', '수평계'),
            prefs.level,
            prefs.copyWith(level: !prefs.level),
          ),
          toggle(
            Icons.bar_chart,
            context.tr('Histogram', '히스토그램'),
            prefs.histogram,
            prefs.copyWith(histogram: !prefs.histogram),
          ),
          toggle(
            Icons.center_focus_strong,
            context.tr('Focus peaking', '초점 피킹'),
            prefs.peaking,
            prefs.copyWith(peaking: !prefs.peaking),
          ),
          IconButton(
            icon: const Icon(Icons.table_chart_outlined),
            tooltip: context.tr('Compatibility', '호환성'),
            onPressed: () => _open(const CompatPage()),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: context.tr('Settings', '설정'),
            onPressed: () => _open(const SettingsPage()),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: session != null
                  ? Preview(session: session)
                  : state.failure != null
                  ? _Failure(code: state.failure!, onRetry: _camera.start)
                  : const Center(child: CircularProgressIndicator()),
            ),
            // Short screens leave the room to the picture.
            if (session != null && MediaQuery.sizeOf(context).height >= 720)
              const SelectedValue(),
            if (state.lenses.length > 1) _Lenses(state: state),
            const ManualControls(),
            if (session != null) _ShootBar(state: state),
          ],
        ),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.code, required this.onRetry});

  final String code;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(failureText(context, code), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onRetry,
            child: Text(context.tr('Try again', '다시 시도')),
          ),
        ],
      ),
    ),
  );
}

class _Lenses extends ConsumerWidget {
  const _Lenses({required this.state});

  final CameraState state;

  String _name(BuildContext context, LensInfo lens) {
    final side = switch (lens.facing) {
      Facing.back => context.tr('Back', '후면'),
      Facing.front => context.tr('Front', '전면'),
      Facing.external => context.tr('External', '외장'),
    };
    final kind = switch (lens.kind) {
      LensKind.ultraWide => context.tr('ultra wide', '초광각'),
      LensKind.wide => context.tr('wide', '광각'),
      LensKind.telephoto => context.tr('tele', '망원'),
      LensKind.unknown => lens.id,
    };
    return '$side $kind';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = state.session?.lens.id ?? ref.watch(prefsProvider).lensId;
    final names = [for (final l in state.lenses) _name(context, l)];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (var i = 0; i < state.lenses.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ChoiceChip(
                // Lenses with the same name are told apart by their id.
                label: Text(
                  names.where((n) => n == names[i]).length > 1
                      ? '${names[i]} ${state.lenses[i].id}'
                      : names[i],
                ),
                selected: state.lenses[i].id == selected,
                onSelected: (_) => ref
                    .read(cameraProvider.notifier)
                    .selectLens(state.lenses[i].id),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShootBar extends ConsumerWidget {
  const _ShootBar({required this.state});

  final CameraState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final camera = ref.read(cameraProvider.notifier);
    final rawSupported = state.session!.lens.raw;
    final raw = prefs.raw && rawSupported;
    return Padding(
      padding: const EdgeInsets.fromLTRB(SlGap.m, SlGap.s, SlGap.m, SlGap.m),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: rawSupported ? () => camera.setRaw(!raw) : null,
                child: Text(
                  rawSupported
                      ? (raw ? 'RAW (DNG)' : 'JPEG')
                      : context.tr(
                          'JPEG\nRAW not supported on this device',
                          'JPEG\nRAW는 이 기기에서 지원 안 함',
                        ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          IconButton.filled(
            key: const ValueKey('shutter'),
            iconSize: 36,
            style: IconButton.styleFrom(fixedSize: const Size.square(72)),
            tooltip: context.tr('Take photo', '사진 찍기'),
            onPressed: state.capturing ? null : camera.shutter,
            icon: state.capturing
                ? const SizedBox.square(
                    dimension: 36,
                    child: CircularProgressIndicator(),
                  )
                : Icon(state.countdown > 0 ? Icons.close : Icons.camera),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  final next =
                      (Prefs.timers.indexOf(prefs.timer) + 1) %
                      Prefs.timers.length;
                  ref
                      .read(prefsProvider.notifier)
                      .change(prefs.copyWith(timer: Prefs.timers[next]));
                },
                icon: const Icon(Icons.timer_outlined),
                label: Text(
                  prefs.timer == 0
                      ? context.tr('Off', '끔')
                      : context.tr('${prefs.timer}s', '${prefs.timer}초'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
