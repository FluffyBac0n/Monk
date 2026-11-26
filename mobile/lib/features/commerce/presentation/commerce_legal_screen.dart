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
    return Scaffold(
      backgroundColor: const Color(0xFFF4F2EC),
      appBar: EurotrexChromeTheme.appBar(
        title: Text(l10n.t(document == 'terms' ? 'Purchase terms' : 'Privacy')),
      ),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: EurotrexPalette.paleBlue),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final paragraph in commerceLegalParagraphs[document]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Text(
                        paragraph,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.55,
                          color: EurotrexPalette.navy,
                        ),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () =>
                        launchUrl(Uri.parse('mailto:info@eurotrex.eu')),
                    icon: const Icon(Icons.mail_outline_rounded, size: 20),
                    label: const Text('info@eurotrex.eu'),
                  ),
                  if (document == 'privacy')
                    TextButton.icon(
                      onPressed: onManageAccount,
                      icon: const Icon(Icons.account_circle_outlined, size: 20),
                      label: Text(l10n.t('Account & purchases')),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
