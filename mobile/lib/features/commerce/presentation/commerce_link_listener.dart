import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/legal/legal_consent_controller.dart';
import 'commerce_controller.dart';
import 'commerce_screens.dart';

final commerceNavigatorKey = GlobalKey<NavigatorState>();

class CommerceLinkListener extends ConsumerStatefulWidget {
  const CommerceLinkListener({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<CommerceLinkListener> createState() =>
      _CommerceLinkListenerState();
}

class _CommerceLinkListenerState extends ConsumerState<CommerceLinkListener>
    with WidgetsBindingObserver {
  CommerceController? _controller;
  Uri? _shown;
  bool _accountOpen = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _changed() {
    if (!mounted) return;
    final consent = ref.read(legalConsentProvider);
    final link = _controller?.pendingLink;
    if (link == null ||
        link == _shown ||
        _accountOpen ||
        consent.isLoading ||
        consent.requiresInitialPrompt) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final navigator = commerceNavigatorKey.currentState;
      if (!mounted ||
          navigator == null ||
          _accountOpen ||
          _controller?.pendingLink != link) {
        return;
      }
      _shown = link;
      _accountOpen = true;
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const AccountPurchasesScreen()),
      );
      _accountOpen = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _controller?.busy == false) {
      unawaited(_controller?.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(legalConsentProvider);
    if (ref.watch(commerceConfigProvider).enabled && _controller == null) {
      _controller = ref.read(commerceProvider);
      _controller!.addListener(_changed);
    }
    _changed();
    return widget.child;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_changed);
    super.dispose();
  }
}
