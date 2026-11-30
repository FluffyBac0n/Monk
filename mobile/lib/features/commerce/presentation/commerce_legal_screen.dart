import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/theme/eurotrex_chrome_theme.dart';
import '../../../core/theme/eurotrex_palette.dart';
import 'commerce_legal_content.g.dart';

/// Native offline copy of the public purchase-account documents.
class CommerceLegalScreen extends StatelessWidget {
  const CommerceLegalScreen({
    super.key,
    required this.document,
    required this.onManageAccount,
  }) : assert(document == 'terms' || document == 'privacy');

  final String document;
  final VoidCallback onManageAccount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sections = document == 'terms'
        ? const [
            (Icons.map_outlined, 'Your map purchase'),
            (Icons.restore_rounded, 'Restore purchases'),
            (Icons.manage_accounts_outlined, 'Accounts & refunds'),
            (Icons.explore_outlined, 'Using your map'),
            (Icons.mail_outline_rounded, 'Contact'),
          ]
        : const [
            (Icons.person_outline_rounded, 'Your account'),
            (Icons.shield_outlined, 'Payments & service providers'),
            (Icons.storage_rounded, 'Data & storage'),
            (Icons.manage_accounts_outlined, 'Reports & account deletion'),
            (Icons.mail_outline_rounded, 'Privacy requests'),
          ];
    final paragraphs = commerceLegalParagraphs[document]!;
    return Theme(
      data: EurotrexPalette.controlsTheme(Theme.of(context)),
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F2EC),
        appBar: EurotrexChromeTheme.appBar(
          title: Text(
            l10n.t(document == 'terms' ? 'Purchase terms' : 'Privacy'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
        body: SelectionArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < paragraphs.length; index++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: EurotrexPalette.paleBlue),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              sections[index].$1,
                              color: EurotrexPalette.blue,
                              size: 21,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.t(sections[index].$2),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: EurotrexPalette.navy,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          paragraphs[index],
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                height: 1.5,
                                color: EurotrexPalette.navy,
                              ),
                        ),
                        if (index == paragraphs.length - 1) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => launchUrl(
                                Uri.parse('mailto:info@eurotrex.eu'),
                              ),
                              icon: const Icon(
                                Icons.mail_outline_rounded,
                                size: 20,
                              ),
                              label: const Text('info@eurotrex.eu'),
                            ),
                          ),
                          if (document == 'privacy')
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: onManageAccount,
                                icon: const Icon(
                                  Icons.account_circle_outlined,
                                  size: 20,
                                ),
                                label: Text(l10n.t('Account & purchases')),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
