import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'commerce_legal_screen.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/eurotrex_chrome_theme.dart';
import '../../../core/theme/eurotrex_palette.dart';
import '../../elevation/domain/route_point.dart';
import '../../elevation/presentation/elevation_controller.dart';
import '../../map/presentation/offline_map_controller.dart';
import '../../map/domain/offline_map_state.dart';
import '../../trails/presentation/selected_trail.dart';
import '../data/purchase_gateway.dart';
import '../domain/commerce_config.dart';
import 'commerce_controller.dart';

const purchasedMapRemovalMessage =
    'Your purchase stays available. You can download this map again at no extra charge. Internet access is required.';

// All entry points open the same purchase/download screen. Store confirmation
// remains native; there is no second in-app paywall on top of a download sheet.
Future<void> downloadMapWithPurchase(
  BuildContext context,
  WidgetRef ref,
  List<RoutePoint> points,
) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) => OfflineMapScreen(
      trailId: ref.read(selectedTrailIdProvider),
      points: points,
    ),
  ),
);

Future<bool> _confirm(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.t(title)),
        content: Text(context.l10n.t(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.t(action)),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _restore(
  BuildContext context,
  CommerceController controller,
) async {
  if (await _confirm(
    context,
    'Restore purchases',
    'Use the Apple or Google account that bought your maps. Restoring may move its purchases from another EuroTrex account to this account.',
    'Restore purchases',
  )) {
    await controller.restore();
    if (context.mounted &&
        controller.message == 'No purchases found for this store account.') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.t('No purchases found for this store account.'),
          ),
        ),
      );
    }
  }
}

class OfflineMapScreen extends ConsumerStatefulWidget {
  const OfflineMapScreen({
    super.key,
    required this.trailId,
    this.points = const [],
  });
  final String trailId;
  final List<RoutePoint> points;

  @override
  ConsumerState<OfflineMapScreen> createState() => _OfflineMapScreenState();
}

class _OfflineMapScreenState extends ConsumerState<OfflineMapScreen> {
  Future<PurchaseOffer>? _offer;
  bool _working = false;
  bool _accountOptionsOpen = false;
  bool _purchaseCheckRequested = false;

  @override
  void initState() {
    super.initState();
    final commerce = ref.read(commerceProvider);
    if (commerce.requiresPurchase(widget.trailId)) {
      _offer = commerce.offer(widget.trailId);
    }
  }

  Future<void> _download([PurchaseOffer? offer]) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final commerce = ref.read(commerceProvider);
      if (commerce.requiresPurchase(widget.trailId) &&
          !commerce.owns(widget.trailId)) {
        if (offer == null || !await commerce.buy(widget.trailId, offer)) return;
      }
      if (!mounted || ref.read(selectedTrailIdProvider) != widget.trailId) {
        return;
      }
      final points = widget.points.isNotEmpty
          ? widget.points
          : ref.read(elevationProvider).value ?? <RoutePoint>[];
      if (points.isEmpty) return;
      // The controller rechecks entitlement and guards duplicate downloads.
      await ref.read(offlineMapProvider.notifier).download(points);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _remove() async {
    if (await _confirm(
      context,
      'Remove download?',
      ref.read(commerceProvider).owns(widget.trailId)
          ? purchasedMapRemovalMessage
          : 'The route, stages and elevation will remain offline. Only the offline map will be removed.',
      'Remove download',
    )) {
      if (!mounted || ref.read(selectedTrailIdProvider) != widget.trailId) {
        return;
      }
      await ref.read(offlineMapProvider.notifier).delete();
    }
  }

  Future<void> _openAccountOptions(bool needsCheck) async {
    setState(() => _accountOptionsOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => _PurchaseAccountOptions(
          trailId: widget.trailId,
          needsCheck: needsCheck,
          onCheck: () async {
            if (mounted) setState(() => _purchaseCheckRequested = true);
            await ref.read(commerceProvider).refresh();
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _accountOptionsOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final commerce = ref.watch(commerceProvider);
    final offline = ref.watch(offlineMapProvider);
    final selectedTrail = ref.watch(selectedTrailIdProvider);
    final points = widget.points.isNotEmpty
        ? widget.points
        : ref.watch(elevationProvider).value ?? <RoutePoint>[];
    final l10n = context.l10n;
    return _CommercePage(
      title: l10n.t('Download offline map'),
      child: ListenableBuilder(
        listenable: commerce,
        builder: (context, _) => FutureBuilder<PurchaseOffer>(
          future: _offer,
          builder: (context, snapshot) {
            final state = offline.value;
            final ready = state?.isReady == true;
            final downloading = state?.isDownloading == true;
            final needsPurchase =
                commerce.requiresPurchase(widget.trailId) &&
                !commerce.owns(widget.trailId);
            final busy = commerce.busy || _working;
            final needsPurchaseCheck =
                !commerce.owns(widget.trailId) &&
                (_purchaseCheckRequested ||
                    {
                      'The purchase could not be confirmed. Check purchases before trying again.',
                      'Payment is pending. Your map will unlock when the store confirms it.',
                      'Please check your purchases again.',
                    }.contains(commerce.message));
            final removalFailed = state?.failure == OfflineMapFailure.removal;
            return LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxHeight < 650 ||
                    MediaQuery.textScalerOf(context).scale(15) > 18;
                final tight =
                    constraints.maxHeight < 500 &&
                    MediaQuery.textScalerOf(context).scale(15) <= 18;
                // With enlarged text, keep checkout above the longer benefit
                // descriptions rather than shrinking text or clipping controls.
                final checkoutFirst =
                    needsPurchase &&
                    snapshot.hasData &&
                    MediaQuery.textScalerOf(context).scale(15) > 18;
                final details = <Widget>[
                  if (ready || downloading)
                    Text(
                      l10n.t(
                        ready
                            ? 'Offline map downloaded'
                            : 'Downloading offline map',
                      ),
                    )
                  else if (commerce.owns(widget.trailId))
                    Text(
                      l10n.t(
                        state?.phase == OfflineMapPhase.notDownloaded
                            ? 'Purchased · Not downloaded'
                            : 'Purchased',
                      ),
                      style: const TextStyle(
                        color: EurotrexPalette.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  else ...[
                    _MapBenefit(
                      Icons.map_rounded,
                      widget.trailId == 'cyprus-e4'
                          ? 'Full route · Paphos ↔ Larnaca'
                          : 'Detailed trail maps',
                      compact: compact,
                    ),
                    SizedBox(
                      height: tight
                          ? 4
                          : compact
                          ? 8
                          : 14,
                    ),
                    _MapBenefit(
                      Icons.wifi_off_rounded,
                      'View maps offline',
                      compact: compact,
                      footnote: true,
                    ),
                    if (commerce.requiresPurchase(widget.trailId)) ...[
                      SizedBox(
                        height: tight
                            ? 4
                            : compact
                            ? 8
                            : 14,
                      ),
                      _MapBenefit(
                        Icons.file_download_rounded,
                        'Download again anytime',
                        compact: compact,
                      ),
                    ],
                  ],
                  SizedBox(height: tight ? 4 : 8),
                  Text(
                    '* ${l10n.t('Directions require internet.')}',
                    key: const ValueKey('offline-directions-note'),
                    textAlign: TextAlign.left,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: const Color(0xFF62717C),
                      height: 1.3,
                    ),
                  ),
                ];
                final topPadding = tight
                    ? 0.0
                    : compact
                    ? 4.0
                    : 20.0;
                final bottomPadding = tight
                    ? 0.0
                    : compact
                    ? 4.0
                    : 24.0;
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    topPadding,
                    16,
                    bottomPadding,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight:
                          constraints.maxHeight > topPadding + bottomPadding
                          ? constraints.maxHeight - topPadding - bottomPadding
                          : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _MapPurchaseCard(
                          compact: compact,
                          tight: tight,
                          imageAsset: widget.trailId == 'cyprus-e4'
                              ? 'assets/branding/cyprus_e4_forest.jpg'
                              : null,
                          title:
                              trailProducts[widget.trailId]?.name ??
                              widget.trailId,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!checkoutFirst) ...details,
                              if (commerce.busy && !downloading) ...[
                                const SizedBox(height: 16),
                                const LinearProgressIndicator(),
                              ],
                              if (commerce.message != null &&
                                  !_accountOptionsOpen)
                                _Message(commerce.message!),
                              if (offline.hasError)
                                const _Message(
                                  'Offline map status could not be read.',
                                ),
                              if (state?.isFailed == true)
                                _Message(
                                  state!.message ??
                                      'Please try the download again.',
                                ),
                              if (downloading) ...[
                                const SizedBox(height: 20),
                                LinearProgressIndicator(value: state!.progress),
                                const SizedBox(height: 8),
                                Text(
                                  '${(state.progress * 100).round()}% · ${formatOfflineBytes(state.completedBytes)}',
                                ),
                              ] else if (ready &&
                                  state!.completedBytes > 0) ...[
                                const SizedBox(height: 12),
                                Text(
                                  formatOfflineBytes(state.completedBytes),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                              SizedBox(
                                height: tight
                                    ? 8
                                    : compact
                                    ? 12
                                    : 32,
                              ),
                              if (offline.isLoading)
                                const Center(child: CircularProgressIndicator())
                              else if (offline.hasError || removalFailed)
                                OutlinedButton.icon(
                                  key: const ValueKey('refresh-offline-map'),
                                  onPressed: busy
                                      ? null
                                      : () => ref
                                            .read(offlineMapProvider.notifier)
                                            .refresh(),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: Text(l10n.t('Check again')),
                                )
                              else if (ready)
                                OutlinedButton.icon(
                                  key: const ValueKey('delete-offline-map'),
                                  onPressed: busy ? null : _remove,
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  label: Text(l10n.t('Remove download')),
                                )
                              else if (!downloading) ...[
                                if (needsPurchase && snapshot.hasData) ...[
                                  const Divider(
                                    color: EurotrexPalette.paleBlue,
                                    height: 1,
                                  ),
                                  SizedBox(height: tight ? 8 : 12),
                                  Text(
                                    l10n.t('One-time purchase'),
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: const Color(0xFF62717C),
                                        ),
                                  ),
                                  SizedBox(height: tight ? 6 : 8),
                                  Text(
                                    snapshot.data!.price,
                                    key: const ValueKey(
                                      'offline-map-store-price',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 32,
                                      height: 1.1,
                                      letterSpacing: -.5,
                                      color: EurotrexPalette.navy,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(height: tight ? 8 : 12),
                                ],
                                if (needsPurchase && snapshot.hasError) ...[
                                  Text(
                                    l10n.t(
                                      'This map is not available to buy yet.',
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            await commerce.refresh();
                                            if (mounted) {
                                              setState(() {
                                                _offer = commerce.offer(
                                                  widget.trailId,
                                                );
                                              });
                                            }
                                          },
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: Text(l10n.t('Try again')),
                                  ),
                                ] else
                                  Align(
                                    alignment: Alignment.center,
                                    child: FilledButton(
                                      key: const ValueKey(
                                        'download-offline-map',
                                      ),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(180, 48),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                          vertical: 12,
                                        ),
                                        backgroundColor: EurotrexPalette.blue,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        textStyle: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      onPressed:
                                          busy ||
                                              points.isEmpty ||
                                              selectedTrail != widget.trailId ||
                                              (needsPurchase &&
                                                  snapshot.data == null)
                                          ? null
                                          : () => _download(snapshot.data),
                                      child: Text(
                                        needsPurchase
                                            ? snapshot.data == null
                                                  ? l10n.t('Loading price…')
                                                  : l10n.t('Buy now')
                                            : l10n.t(
                                                commerce.owns(widget.trailId)
                                                    ? 'Download again'
                                                    : 'Download map',
                                              ),
                                      ),
                                    ),
                                  ),
                                if (points.isEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    l10n.t('Download the route data first.'),
                                  ),
                                ],
                              ],
                              SizedBox(
                                height: tight
                                    ? 4
                                    : compact
                                    ? 8
                                    : 16,
                              ),
                              const _CommerceLegalLinks(compact: true),
                              if (checkoutFirst) ...[
                                const SizedBox(height: 20),
                                ...details,
                              ],
                            ],
                          ),
                        ),
                        if (commerce.requiresPurchase(widget.trailId))
                          Padding(
                            padding: EdgeInsets.only(top: compact ? 4 : 20),
                            child: Column(
                              key: const ValueKey('purchase-footer'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!downloading && compact)
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: TextButton(
                                          key: const ValueKey(
                                            'restore-purchases-link',
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () =>
                                                    _restore(context, commerce),
                                          child: Text(l10n.t('Restore')),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: TextButton(
                                          key: const ValueKey(
                                            'purchase-account-options',
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () => _openAccountOptions(
                                                  needsPurchaseCheck,
                                                ),
                                          child: Text(
                                            l10n.t(
                                              commerce.account == null
                                                  ? 'Sign in with email'
                                                  : 'Manage account',
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (!downloading && !compact) ...[
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        l10n.t('Already purchased?'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: const Color(0xFF62717C),
                                            ),
                                      ),
                                      TextButton(
                                        key: const ValueKey(
                                          'restore-purchases-link',
                                        ),
                                        onPressed: busy
                                            ? null
                                            : () => _restore(context, commerce),
                                        child: Text(l10n.t('Restore')),
                                      ),
                                    ],
                                  ),
                                  Center(
                                    child: TextButton.icon(
                                      key: const ValueKey(
                                        'purchase-account-options',
                                      ),
                                      onPressed: busy
                                          ? null
                                          : () => _openAccountOptions(
                                              needsPurchaseCheck,
                                            ),
                                      iconAlignment: IconAlignment.end,
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        l10n.t(
                                          commerce.account == null
                                              ? 'Sign in with email'
                                              : 'Manage account',
                                        ),
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: EurotrexPalette.navy,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _PurchaseAccountOptions extends ConsumerWidget {
  const _PurchaseAccountOptions({
    required this.trailId,
    required this.needsCheck,
    required this.onCheck,
  });
  final String trailId;
  final bool needsCheck;
  final Future<void> Function() onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commerce = ref.watch(commerceProvider);
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: commerce,
      builder: (context, _) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.t(
                        commerce.account == null
                            ? 'Sign in with email'
                            : 'Manage account',
                      ),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: EurotrexPalette.navy,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('close-purchase-account-options'),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (commerce.account == null) ...[
                Text(
                  l10n.t(
                    'Optional. Sign in to use your purchases on iPhone and Android.',
                  ),
                  style: const TextStyle(color: Color(0xFF62717C), height: 1.4),
                ),
                const SizedBox(height: 20),
                const _EmailSignInForm(),
              ] else ...[
                Text(
                  commerce.account!.email,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    final navigator = Navigator.of(context);
                    navigator.pop();
                    navigator.push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const AccountPurchasesScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.account_circle_outlined),
                  label: Text(l10n.t('Account & purchases')),
                ),
                TextButton.icon(
                  key: const ValueKey('switch-purchase-account'),
                  onPressed: commerce.busy
                      ? null
                      : () async {
                          if (await _confirm(
                            context,
                            'Use another email',
                            'Downloaded maps stay on this device. Sign in again to access your purchases.',
                            'Sign out',
                          )) {
                            await commerce.signOut();
                          }
                        },
                  icon: const Icon(Icons.switch_account_outlined, size: 20),
                  label: Text(l10n.t('Use another email')),
                ),
              ],
              if (commerce.busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
              ],
              if (commerce.message != null) _Message(commerce.message!),
              if (needsCheck && !commerce.owns(trailId))
                TextButton.icon(
                  onPressed: commerce.busy ? null : onCheck,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  label: Text(l10n.t('Check purchases')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Product details and the primary action share a single, focused card.
class _MapPurchaseCard extends StatelessWidget {
  const _MapPurchaseCard({
    required this.title,
    required this.child,
    this.imageAsset,
    required this.compact,
    this.tight = false,
  });
  final bool compact;
  final bool tight;
  final String title;
  final Widget child;
  final String? imageAsset;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: EurotrexPalette.paleBlue),
      boxShadow: const [
        BoxShadow(
          color: Color(0x101B3346),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Positioned.fill(
              child: imageAsset == null
                  ? const ColoredBox(color: Color(0xFF213D50))
                  : Image.asset(
                      imageAsset!,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -.25),
                      excludeFromSemantics: true,
                    ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x55303E4E), Color(0xEB172C34)],
                  ),
                ),
              ),
            ),
            Container(
              key: const ValueKey('offline-map-hero'),
              width: double.infinity,
              constraints: BoxConstraints(
                minHeight: tight
                    ? 56
                    : compact
                    ? 64
                    : 140,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 16 : 24,
                vertical: compact ? 12 : 24,
              ),
              alignment: Alignment.centerLeft,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: tight ? 28 : 32,
                      height: 1.1,
                      letterSpacing: -.6,
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    bottom: -14,
                    width: 36,
                    height: 3,
                    child: ColoredBox(color: Color(0xFFF0CA55)),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 24,
            tight
                ? 12
                : compact
                ? 20
                : 36,
            compact ? 16 : 24,
            tight
                ? 6
                : compact
                ? 12
                : 24,
          ),
          child: child,
        ),
      ],
    ),
  );
}

class _MapBenefit extends StatelessWidget {
  const _MapBenefit(
    this.icon,
    this.label, {
    required this.compact,
    this.footnote = false,
  });
  final bool footnote;
  final bool compact;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Container(
        width: compact ? 32 : 36,
        height: compact ? 32 : 36,
        decoration: BoxDecoration(
          color: EurotrexPalette.paleBlue.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 21, color: EurotrexPalette.navy),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          "${context.l10n.t(label).replaceAll('↔', '⇄')}${footnote ? '*' : ''}",
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: EurotrexPalette.navy,
            height: 1.4,
          ),
        ),
      ),
    ],
  );
}

class AccountPurchasesScreen extends ConsumerStatefulWidget {
  const AccountPurchasesScreen({super.key});
  @override
  ConsumerState<AccountPurchasesScreen> createState() =>
      _AccountPurchasesScreenState();
}

class _AccountPurchasesScreenState
    extends ConsumerState<AccountPurchasesScreen> {
  @override
  Widget build(BuildContext context) {
    final commerce = ref.watch(commerceProvider);
    final l10n = context.l10n;
    final selectedTrail = ref.watch(selectedTrailIdProvider);
    final offlineMap = ref.watch(offlineMapProvider);
    final points = ref.watch(elevationProvider).value ?? <RoutePoint>[];
    return _CommercePage(
      title: l10n.t('Account & purchases'),
      child: ListenableBuilder(
        listenable: commerce,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            if (commerce.busy) const LinearProgressIndicator(),
            if (commerce.message != null) _Message(commerce.message!),
            CommerceCard(
              icon: Icons.account_circle_outlined,
              title: l10n.t(
                commerce.account == null
                    ? 'Your trails, on any device'
                    : 'Your account',
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (commerce.account != null) Text(commerce.account!.email),
                  if (commerce.account == null ||
                      commerce.pendingLink != null) ...[
                    Text(
                      l10n.t(
                        'Optional. Sign in to use your purchases on iPhone and Android.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const _EmailSignInForm(),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            _Heading(l10n.t('My trails')),
            const SizedBox(height: 12),
            for (final product in trailProducts.values)
              CommerceCard(
                icon: Icons.map_outlined,
                title: product.name,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.t(
                        commerce.owns(product.trailId)
                            ? product.trailId == selectedTrail &&
                                      offlineMap.value?.phase ==
                                          OfflineMapPhase.notDownloaded
                                  ? 'Purchased · Not downloaded'
                                  : 'Purchased'
                            : commerce.access == null
                            ? 'Checking purchases…'
                            : 'Not purchased',
                      ),
                    ),
                    if (product.trailId == selectedTrail) ...[
                      if (!(commerce.owns(product.trailId) &&
                          offlineMap.value?.phase ==
                              OfflineMapPhase.notDownloaded))
                        Text(
                          l10n.t(
                            offlineMap.value?.isReady == true
                                ? 'Offline map downloaded'
                                : 'Offline map not downloaded',
                          ),
                        ),
                      if (offlineMap.value?.isDownloading == true)
                        LinearProgressIndicator(
                          value: offlineMap.value?.progress,
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: commerce.busy
                              ? null
                              : () => downloadMapWithPurchase(
                                  context,
                                  ref,
                                  points,
                                ),
                          icon: const Icon(Icons.file_download_outlined),
                          label: Text(
                            l10n.t(
                              commerce.owns(product.trailId) &&
                                      offlineMap.value?.phase ==
                                          OfflineMapPhase.notDownloaded
                                  ? 'Download again'
                                  : 'Offline map',
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: commerce.busy
                  ? null
                  : () => _restore(context, commerce),
              icon: const Icon(Icons.restore),
              label: Text(l10n.t('Restore purchases')),
            ),
            TextButton(
              onPressed: commerce.busy ? null : commerce.refresh,
              child: Text(l10n.t('Check purchases')),
            ),
            if (commerce.account != null) ...[
              TextButton(
                onPressed: commerce.busy
                    ? null
                    : () async {
                        if (await _confirm(
                          context,
                          'Sign out',
                          'Downloaded maps stay on this device. Sign in again to access your purchases.',
                          'Sign out',
                        )) {
                          await commerce.signOut();
                        }
                      },
                child: Text(l10n.t('Sign out')),
              ),
              TextButton(
                onPressed: commerce.busy
                    ? null
                    : () => commerce.sendLink(commerce.account!.email),
                child: Text(l10n.t('Verify email again')),
              ),
              TextButton(
                onPressed: commerce.busy
                    ? null
                    : () async {
                        if (await _confirm(
                          context,
                          'Delete account',
                          'Verify your email again before deleting. Your purchase account will be deleted. This does not refund store purchases or remove downloaded maps.',
                          'Delete account',
                        )) {
                          await commerce.deleteAccount();
                        }
                      },
                child: Text(
                  l10n.t('Delete account'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const _CommerceLegalLinks(),
          ],
        ),
      ),
    );
  }
}

class _CommercePage extends StatelessWidget {
  const _CommercePage({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F2EC),
    appBar: EurotrexChromeTheme.appBar(
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ),
    body: Theme(
      data: EurotrexPalette.controlsTheme(Theme.of(context)),
      child: SafeArea(top: false, child: child),
    ),
  );
}

/// Uses the same compact card treatment as the trail Settings screen.
class CommerceCard extends StatelessWidget {
  const CommerceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
  });
  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: EurotrexPalette.paleBlue),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: EurotrexPalette.paleBlue,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: EurotrexPalette.navy, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );
}

class _EmailSignInForm extends ConsumerStatefulWidget {
  const _EmailSignInForm();
  @override
  ConsumerState<_EmailSignInForm> createState() => _EmailSignInFormState();
}

class _EmailSignInFormState extends ConsumerState<_EmailSignInForm> {
  final _email = TextEditingController();
  @override
  void initState() {
    super.initState();
    final commerce = ref.read(commerceProvider);
    _email.text = commerce.account?.email ?? commerce.pendingEmail ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commerce = ref.watch(commerceProvider);
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: commerce,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _email,
            enabled: !commerce.busy,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: l10n.t('Email address')),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: commerce.busy
                ? null
                : () => commerce.pendingLink != null
                      ? commerce.completeLink(_email.text)
                      : commerce.sendLink(_email.text),
            icon: const Icon(Icons.mail_outline),
            label: Text(
              l10n.t(
                commerce.pendingLink != null
                    ? 'Complete sign-in'
                    : 'Send sign-in link',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 10),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: Color(0xFFE5BF40), width: 3)),
    ),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      text == 'No purchases found for this store account.'
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(context.l10n.t(text)),
          ),
        );
}

class _CommerceLegalLinks extends StatelessWidget {
  const _CommerceLegalLinks({this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final item in {
        (compact ? 'Terms' : 'Purchase terms'): 'terms',
        'Privacy': 'privacy',
      }.entries)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF62717C),
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (legalContext) => CommerceLegalScreen(
                document: item.value,
                onManageAccount: () => Navigator.of(legalContext).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountPurchasesScreen(),
                  ),
                ),
              ),
            ),
          ),
          child: Text(context.l10n.t(item.key)),
        ),
    ],
  );
}
