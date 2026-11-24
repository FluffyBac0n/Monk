import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/eurotrex_chrome_theme.dart';
import '../../../core/theme/eurotrex_palette.dart';
import '../../elevation/domain/route_point.dart';
import '../../elevation/presentation/elevation_controller.dart';
import '../../map/presentation/offline_map_controller.dart';
import '../../trails/presentation/selected_trail.dart';
import '../data/purchase_gateway.dart';
import '../domain/commerce_config.dart';
import 'commerce_controller.dart';

Future<void> downloadMapWithPurchase(
  BuildContext context,
  WidgetRef ref,
  List<RoutePoint> points,
) async {
  final trailId = ref.read(selectedTrailIdProvider);
  final commerce = ref.read(commerceProvider);
  if (!await commerce.canDownload(trailId)) {
    if (!context.mounted) return;
    final purchased = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TrailPurchaseSheet(trailId: trailId),
    );
    if (purchased != true) return;
  }
  if (!context.mounted || ref.read(selectedTrailIdProvider) != trailId) return;
  await ref.read(offlineMapProvider.notifier).download(points);
}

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

class TrailPurchaseSheet extends ConsumerStatefulWidget {
  const TrailPurchaseSheet({super.key, required this.trailId});
  final String trailId;
  @override
  ConsumerState<TrailPurchaseSheet> createState() => _TrailPurchaseSheetState();
}

class _TrailPurchaseSheetState extends ConsumerState<TrailPurchaseSheet> {
  late Future<PurchaseOffer> _offer;
  @override
  void initState() {
    super.initState();
    _offer = ref.read(commerceProvider).offer(widget.trailId);
  }

  @override
  Widget build(BuildContext context) {
    final commerce = ref.watch(commerceProvider);
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: commerce,
      builder: (context, _) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Heading(l10n.t('Offline map')),
              const SizedBox(height: 12),
              Text(
                trailProducts[widget.trailId]!.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(l10n.t('Buy once. Download again at no extra charge.')),
              const SizedBox(height: 16),
              if (commerce.busy) const LinearProgressIndicator(),
              if (commerce.message != null) _Message(commerce.message!),
              if (commerce.owns(widget.trailId))
                FilledButton.icon(
                  onPressed: commerce.busy
                      ? null
                      : () => Navigator.pop(context, true),
                  icon: const Icon(Icons.download_outlined),
                  label: Text(l10n.t('Download map')),
                )
              else ...[
                if (commerce.account == null) ...[
                  Text(
                    l10n.t(
                      'Sign in to use your purchases on iPhone and Android.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: commerce.busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const AccountPurchasesScreen(),
                            ),
                          ),
                    icon: const Icon(Icons.mail_outline),
                    label: Text(l10n.t('Continue with email')),
                  ),
                ],
                FutureBuilder<PurchaseOffer>(
                  future: _offer,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Column(
                        children: [
                          Text(l10n.t('This map is not available to buy yet.')),
                          TextButton(
                            onPressed: commerce.busy
                                ? null
                                : () async {
                                    await commerce.refresh();
                                    if (mounted) {
                                      setState(
                                        () => _offer = commerce.offer(
                                          widget.trailId,
                                        ),
                                      );
                                    }
                                  },
                            child: Text(l10n.t('Try again')),
                          ),
                        ],
                      );
                    }
                    final offer = snapshot.data;
                    return FilledButton.icon(
                      onPressed: offer == null || commerce.busy
                          ? null
                          : () async {
                              if (await commerce.buy(widget.trailId, offer) &&
                                  context.mounted) {
                                Navigator.pop(context, true);
                              }
                            },
                      icon: const Icon(Icons.shopping_bag_outlined),
                      label: Text(
                        offer == null
                            ? l10n.t('Loading price…')
                            : '${l10n.t(commerce.account == null ? 'Buy as guest' : 'Buy map')} · ${offer.price}',
                      ),
                    );
                  },
                ),
              ],
              TextButton.icon(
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
              const _CommerceLegalLinks(),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountPurchasesScreen extends ConsumerStatefulWidget {
  const AccountPurchasesScreen({super.key});
  @override
  ConsumerState<AccountPurchasesScreen> createState() =>
      _AccountPurchasesScreenState();
}

class _AccountPurchasesScreenState
    extends ConsumerState<AccountPurchasesScreen> {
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
    final selectedTrail = ref.watch(selectedTrailIdProvider);
    final offlineMap = ref.watch(offlineMapProvider);
    final points = ref.watch(elevationProvider).value ?? <RoutePoint>[];
    return Scaffold(
      appBar: EurotrexChromeTheme.appBar(
        title: Text(l10n.t('Account & purchases')),
      ),
      body: Theme(
        data: EurotrexPalette.controlsTheme(Theme.of(context)),
        child: ListenableBuilder(
          listenable: commerce,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (commerce.busy) const LinearProgressIndicator(),
              if (commerce.message != null) _Message(commerce.message!),
              _Heading(
                l10n.t(
                  commerce.account == null
                      ? 'Your trails, on any device'
                      : 'Your account',
                ),
              ),
              const SizedBox(height: 16),
              if (commerce.account != null) Text(commerce.account!.email),
              if (commerce.account == null || commerce.pendingLink != null) ...[
                TextField(
                  controller: _email,
                  enabled: !commerce.busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                    labelText: l10n.t('Email address'),
                  ),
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
              const SizedBox(height: 24),
              _Heading(l10n.t('My trails')),
              const SizedBox(height: 12),
              for (final product in trailProducts.values)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          product.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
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
                          else if (offlineMap.value?.isReady != true)
                            OutlinedButton.icon(
                              onPressed: commerce.busy || points.isEmpty
                                  ? null
                                  : () => downloadMapWithPurchase(
                                      context,
                                      ref,
                                      points,
                                    ),
                              icon: const Icon(Icons.download_outlined),
                              label: Text(l10n.t('Download map')),
                            ),
                        ],
                      ],
                    ),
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
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              const _CommerceLegalLinks(),
            ],
          ),
        ),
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
