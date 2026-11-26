import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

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
  bool _showEmail = false;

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
      'Remove offline map?',
      'The route, stages and elevation will remain offline. Only the offline map will be removed.',
      'Remove',
    )) {
      if (!mounted || ref.read(selectedTrailIdProvider) != widget.trailId) {
        return;
      }
      await ref.read(offlineMapProvider.notifier).delete();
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
      title: l10n.t('Offline map'),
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
            final removalFailed = state?.failure == OfflineMapFailure.removal;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: [
                _MapPurchaseCard(
                  ready: ready,
                  title: trailProducts[widget.trailId]?.name ?? widget.trailId,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ready || downloading)
                        Text(
                          l10n.t(
                            ready
                                ? 'Offline map downloaded'
                                : 'Downloading offline map',
                          ),
                        )
                      else ...[
                        const _MapBenefit(
                          Icons.map_outlined,
                          'Detailed map along the trail',
                        ),
                        const SizedBox(height: 14),
                        const _MapBenefit(
                          Icons.wifi_off_rounded,
                          'Use your downloaded map offline',
                        ),
                        if (commerce.requiresPurchase(widget.trailId)) ...[
                          const SizedBox(height: 14),
                          const _MapBenefit(
                            Icons.download_rounded,
                            'Download again at no extra charge',
                          ),
                        ],
                      ],
                      if (commerce.busy && !downloading) ...[
                        const SizedBox(height: 16),
                        const LinearProgressIndicator(),
                      ],
                      if (commerce.message != null) _Message(commerce.message!),
                      if (offline.hasError)
                        const _Message('Offline map status could not be read.'),
                      if (state?.isFailed == true)
                        _Message(
                          state!.message ?? 'Please try the download again.',
                        ),
                      if (downloading) ...[
                        const SizedBox(height: 20),
                        LinearProgressIndicator(value: state!.progress),
                        const SizedBox(height: 8),
                        Text(
                          '${(state.progress * 100).round()}% · ${formatOfflineBytes(state.completedBytes)}',
                        ),
                      ] else if (ready && state!.completedBytes > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          formatOfflineBytes(state.completedBytes),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                      const SizedBox(height: 20),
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
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: Text(l10n.t('Remove offline map')),
                        )
                      else if (!downloading) ...[
                        if (needsPurchase && snapshot.hasData) ...[
                          const Divider(
                            color: EurotrexPalette.paleBlue,
                            height: 1,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            snapshot.data!.price,
                            key: const ValueKey('offline-map-store-price'),
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(
                                  color: EurotrexPalette.navy,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.t('One-time purchase'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: const Color(0xFF62717C)),
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (needsPurchase && snapshot.hasError) ...[
                          Text(l10n.t('This map is not available to buy yet.')),
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    await commerce.refresh();
                                    if (mounted) {
                                      setState(() {
                                        _offer = commerce.offer(widget.trailId);
                                      });
                                    }
                                  },
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(l10n.t('Try again')),
                          ),
                        ] else
                          FilledButton.icon(
                            key: const ValueKey('download-offline-map'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              textStyle: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            onPressed:
                                busy ||
                                    points.isEmpty ||
                                    selectedTrail != widget.trailId ||
                                    (needsPurchase && snapshot.data == null)
                                ? null
                                : () => _download(snapshot.data),
                            icon: Icon(
                              needsPurchase
                                  ? Icons.shopping_bag_outlined
                                  : Icons.download_rounded,
                            ),
                            label: Text(
                              needsPurchase
                                  ? snapshot.data == null
                                        ? l10n.t('Loading price…')
                                        : l10n.t('Buy & download')
                                  : l10n.t('Download map'),
                            ),
                          ),
                        if (points.isEmpty) ...[
                          const SizedBox(height: 10),
                          Text(l10n.t('Download the route data first.')),
                        ],
                      ],
                    ],
                  ),
                ),
                if (commerce.requiresPurchase(widget.trailId)) ...[
                  const SizedBox(height: 16),
                  if (commerce.account == null && !ready && !downloading)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_showEmail || commerce.pendingLink != null)
                            CommerceCard(
                              icon: Icons.mail_outline,
                              title: l10n.t('Continue with email'),
                              child: const _EmailSignInForm(),
                            )
                          else
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => setState(() => _showEmail = true),
                              icon: const Icon(Icons.mail_outline, size: 19),
                              label: Text(l10n.t('Continue with email')),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.t(
                              'Optional. Sign in to use your purchases on iPhone and Android.',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: const Color(0xFF62717C),
                                  height: 1.4,
                                ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  if (!downloading)
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => _restore(context, commerce),
                          icon: const Icon(Icons.restore),
                          label: Text(l10n.t('Restore purchases')),
                        ),
                        TextButton.icon(
                          onPressed: busy ? null : commerce.refresh,
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(l10n.t('Check purchases')),
                        ),
                      ],
                    ),
                  const _CommerceLegalLinks(),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

// A restrained version of the original payment mock-up: clear benefits,
// the store's actual price, and one primary action. No additional map SDK load.
class _MapPurchaseCard extends StatelessWidget {
  const _MapPurchaseCard({
    required this.title,
    required this.ready,
    required this.child,
  });
  final String title;
  final bool ready;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: EurotrexPalette.paleBlue),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFFEDF3F6), Color(0xFFF6F9FA)],
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      left: BorderSide(color: Color(0xFFE5BF40), width: 3),
                    ),
                  ),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: EurotrexPalette.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .85),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    ready ? Icons.offline_pin_rounded : Icons.map_outlined,
                    color: ready
                        ? const Color(0xFF277653)
                        : EurotrexPalette.blue,
                    size: 28,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.all(20), child: child),
      ],
    ),
  );
}

class _MapBenefit extends StatelessWidget {
  const _MapBenefit(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 20, color: EurotrexPalette.blue),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          context.l10n.t(label),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
                            ? 'Purchased'
                            : commerce.access == null
                            ? 'Checking purchases…'
                            : 'Not purchased',
                      ),
                    ),
                    if (product.trailId == selectedTrail) ...[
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
                          icon: const Icon(Icons.download_outlined),
                          label: Text(l10n.t('Offline map')),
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
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(context.l10n.t(text)),
    ),
  );
}

class _CommerceLegalLinks extends StatelessWidget {
  const _CommerceLegalLinks();
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final item in const {
        'Purchase terms': 'terms',
        'Privacy': 'privacy',
      }.entries)
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse('https://eurotrex.firebaseapp.com/account/${item.value}'),
            mode: LaunchMode.externalApplication,
          ),
          child: Text(context.l10n.t(item.key)),
        ),
    ],
  );
}
