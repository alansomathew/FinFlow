import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_theme.dart';
import '../services/app_lock_service.dart';

/// Covers the whole app with a lock screen while App lock says so, and
/// tells the lock when the app is left and returned to.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  bool _prompting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    if (state == AppLifecycleState.paused) lock.onPaused();
    if (state == AppLifecycleState.resumed) lock.onResumed();
  }

  Future<void> _unlock() async {
    if (_prompting) return;
    setState(() => _prompting = true);
    await ref.read(appLockProvider.notifier).unlock();
    if (mounted) setState(() => _prompting = false);
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    // Ask straight away each time the lock screen appears.
    ref.listen<AppLockState>(appLockProvider, (previous, next) {
      final justLocked = next.locked && !(previous?.locked ?? false);
      if (justLocked) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
      }
    });

    final colors = context.colors;
    return Stack(
      children: [
        widget.child,
        if (!lock.ready)
          Positioned.fill(child: ColoredBox(color: colors.background)),
        if (lock.ready && lock.locked)
          Positioned.fill(
            child: Material(
              color: colors.background,
              child: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_rounded, size: 56, color: colors.primary),
                      const SizedBox(height: 16),
                      Text(
                        'FinFlow is locked',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Use your fingerprint, face or screen lock.',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: _prompting ? null : _unlock,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('Unlock'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
