# EuroTrex map purchases and passwordless sign-in

Implementation status: source integration and isolated tests are available. The
commerce backend and account support pages were deployed to `eurotrex` on
24 November 2026. On 25 November the user approved enabling checkout for testing;
`commerceConfig/public.salesEnabled` is now **true**, verified by a server read.
This switch affects all payment-enabled builds. Runtime prices come from the store.

### iOS sandbox purchase reset — verified 1 December 2026

Clearing Apple's sandbox purchase history alone did **not** remove the purchased
state in EuroTrex. RevenueCat still held an active, unlimited-duration entitlement
for `cyprus_e4_offline` / `trail_cyprus_e4`. The app reads ownership through
RevenueCat's customer information, which can also be cached on the device.

In this test, the customer was an anonymous iOS customer with a sandbox purchase
from 30 November and no production purchases shown. After the user's approval,
we deleted that RevenueCat customer through the dashboard and verified that an
exact customer-ID search returned no results. The user then confirmed the reset
worked. This confirms the reset behavior, not a new completed checkout.

To repeat a sandbox purchase test:

1. Close EuroTrex. On the iPhone, open **Settings → Developer → Sandbox Apple
   Account → Manage → Clear Purchase History**. Sign out and back into that
   **Sandbox Apple Account** to clear Apple's local history cache. This reset
   does not require signing out of iCloud. Allow time for Apple to finish clearing
   the history; these controls apply to the selected sandbox tester.
2. In **RevenueCat → EuroTrex → Customers**, identify the exact app customer used
   for the test. Check both sandbox and production views, including purchase
   history and any linked App User IDs. Do not select a customer merely because
   it is the most recent record.
3. If the sandbox entitlement remains active, obtain approval to permanently
   delete this disposable test customer and its transaction/receipt history.
   Use **Manage → Delete Customer**, enter `confirm`, and submit. The sandbox
   display toggle is only a filter: deleting a customer removes its production
   data too, so never use this procedure on a customer with real purchases.
4. Verify completion through the dashboard's exact customer-ID search. Deletion
   may take up to a minute. For API-based verification, follow the asynchronous
   deletion rules below; do not use the v1 Get or Create Subscriber endpoint,
   which can recreate a deleted customer.
5. Fully close and reopen EuroTrex while online, then check **Cyprus E4 → Download
   offline map**. If the purchased state remains, allow a few minutes and reopen
   again for cached customer information to refresh. Investigate the current
   customer ID and Apple receipt if the entitlement returns; do not repeatedly
   delete unrelated records.

This dashboard reset leaves the Firebase/EuroTrex login intact. The verified case
was anonymous and required no Firestore changes. For an email-linked customer,
also check the separate `commerceAccessSandbox/{uid}` mirror and reconcile it
through the existing account-registration flow after RevenueCat reflects the
reset. That signed-in reset case was not verified here. Do not use the app's
**Delete account** action for a purchase-only test reset: it also deletes the
customer's Firebase login. Do not change production access or the sales switch.

Already downloaded maps are separate from purchase ownership and remain on the
device. Removing a downloaded map does not reset a purchase, and resetting the
test purchase does not automatically erase map files.

References: [Apple sandbox reset instructions](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox),
[RevenueCat sandbox testing](https://www.revenuecat.com/docs/test-and-launch/sandbox/apple-app-store),
[RevenueCat customer deletion](https://www.revenuecat.com/docs/dashboard-and-metrics/customer-profile#delete-customer).

### Live store retest — 25 November 2026

- After the user's App Store Connect corrections, the real iOS RevenueCat SDK
  check passed on a disposable iPhone 17 Pro simulator. Connection/customer lookup,
  offering `default`, package `cyprus_e4`, product `cyprus_e4_offline` and a positive
  localized store price all passed. The test storefront returned **$8.99**.
- The previous SDK 23 / missing-product failure is no longer reproduced.
  Historical agreement and product failures below describe the earlier state.
- Initially read `salesEnabled: false`, then changed only that field to true
  after explicit user approval, using an update-time precondition, and verified
  the saved value. The simulator's Buy & download action now reaches Apple's
  Apple Account sign-in prompt. Cancel returned to the purchase screen without
  starting a download. No credentials were entered.
- Product retrieval and checkout initiation are verified. A completed purchase,
  restore, entitlement delivery and transaction-triggered webhook remain unverified;
  the user is completing the test using the installed TestFlight app.
- Sanitized evidence: `mobile/build/releases/ios/commerce-readiness/2026-11-25/store-check.txt`.
  The disposable simulator was removed; the regular simulator's data is preserved.
- Reloaded the regular iPhone 17 Pro simulator and verified Map → download shows
  **Buy & download · $8.99** in the unified screen. The simulator remains ready
  on that screen after cancelling the sandbox sign-in prompt.

### Unified mobile flow — 24 November 2026

- Map download, Settings download and Account & purchases now open the same
  Offline map screen. It uses the existing gradient header, sand background,
  rounded white cards and blue controls.
- Unowned maps show the localized store price with **Buy & download**. A verified
  entitlement starts the download on the same screen, which displays progress,
  completion and removal. Purchased maps show **Download map**. Native Apple /
  Google checkout confirmation remains separate, as required by the stores.
- Email sign-in is optional and expands inline. Restore retains its explicit
  confirmation and does not purchase or automatically download a map.
- Cancellation, unconfirmed payments, retrying a failed download without another
  purchase, removal confirmation and initially unavailable store recovery have
  widget coverage. All 309 shared tests passed before the final recovery fix;
  all nine affected UI tests passed afterward. Analyzer is clean. These tests use
  fake billing and do not establish a real store purchase.
- Visually checked the normal iPhone 17 Pro simulator: Settings → Account &
  purchases, its Offline map action, and Map → download all render correctly.
  The map entry opens the unified screen directly; optional email expands inline.
  Store-unavailable retry returns without a UI exception. No real purchase or
  restore was performed, and no TestFlight replacement was uploaded.

### Live setup — 24 November 2026

- The user saved the RevenueCat V1 server key in Secret Manager. A server API
  request succeeded without exposing the key.
- Created a separate authenticated webhook secret; both secrets are bound only
  to the functions that need them. The configured app allowlist is
  `app6077b336ac` (EuroTrex iOS).
- Deployed `registerCommerceCustomer`, `deleteCommerceAccount`,
  `revenueCatWebhook`, and `retryCommerceJobs`, plus the commerce Firestore rules.
  The previous live rules matched the repository baseline before deployment.
- Verified both callables and the webhook reject unauthorized requests with HTTP
  401. An authenticated synthetic TEST webhook returned HTTP 200. The scheduled
  retry function remains private.
- Enabled Firebase email-link sign-in by setting `signIn.email.passwordRequired`
  to false. The API omits this false/default field on subsequent reads; existing
  email/password authentication stays enabled.
- Published `/account/sign-in/`, `/account/terms/`, `/account/privacy/`, and
  `/account/delete/`; all return HTTP 200. The default Firebase Hosting site had
  no previous releases. Deployment uses `firebase.commerce-hosting.json` and
  does not change the main EuroTrex website.
- Firebase's Apple association file returns the expected
  `5B7KGRSAGA.com.eurotrex.e4` application identifier and auth-link coverage.
- Verified TTL is ACTIVE for `commerceEvents.expiresAt`; the reconciliation
  schedule is ENABLED every 15 minutes.
- The user saved RevenueCat webhook `whintgr3c4a15353cd0442a9ead2d1a82a2162b`,
  both environments/all event types, restricted to EuroTrex iOS. A test sent
  through RevenueCat returned HTTP 200 and `{"received":true}`. The temporary
  local header file was removed.
- Built and exported payment-enabled iOS candidate 1.0.0 (5), with production
  App Attest and sandbox entitlements allowed for TestFlight. The distribution
  IPA signature/profile checks passed. Apple validation succeeded with missing
  dSYM warnings for MapboxCommon, MapboxCoreMaps and objective_c. Xcode upload
  completed; build 5 is now **Testing** in the approved manual **EuroTrex Internal**
  group. The approved personal Apple Account is **Invited**. No purchase, restore or App Store submission
  is verified. A fresh isolated simulator retest after the metadata fix still
  returned StoreKit/RevenueCat error 23 for missing Apple product details; SDK
  connection/customer lookup passed and the temporary simulator was removed.

Apple payment blocker confirmed in App Store Connect Business → Eurotrex Ltd:
Paid Apps Agreement is **Pending User Info**. Banking is **Processing** (Apple
asks to allow 24 hours), and both U.S. Certificate of Foreign Status of
Beneficial Owner and U.S. Substitute Form W-8BEN-E show **Missing Tax Info**.
The Account Holder must complete the required forms and await Active status.
Do not retry store-product tests repeatedly before this changes. RevenueCat's
troubleshooting guide identifies inactive paid agreements/banking/tax setup as
an empty-product cause:
https://revenuecat.github.io/codelabs/troubleshooting/fetching-offerings/

With explicit user approval, sent an App Store Connect Developer invitation to
Andreas's personal Apple Account, restricted to EuroTrex, with certificate
access and app creation disabled. The user accepted the invitation, was added to **EuroTrex Internal**, and Apple
confirmed the tester status **Invited**. The group contains build 1.0.0 (5),
which is now **Testing**. The user installed build 1.0.0 (5) through the separate TestFlight invitation
and confirmed the home screen opens successfully. Purchase, restore, production
App Attest flows, email-link delivery and full real-device regression remain
unverified.

Apple processed build 5. Its encryption questionnaire was completed with
standard encryption (Firebase/gRPC includes BoringSSL). The user explicitly
confirmed this beta is for testing outside France. Revisit the declaration
before expanding this build or a public release to France; do not silently
reuse this distribution answer for a worldwide release.

The historical connection checks below record the sequence before deployment;
this section supersedes their live-configuration status.

## RevenueCat: start here

### iOS connection check — 24 November 2026

Subsequent release preparation: inspected App Store Connect app `6755178259`
(EuroTrex) and IAP `6838756929` (`cyprus_e4_offline`). The purchase was missing
its localized display name/description; saved English (U.S.) name
"Cyprus E4 Offline Map" and description "Download the Cyprus E4 trail map for
offline use." Availability already covered all countries, with Cyprus as the
base pricing country. Review screenshot is still missing. The current app's
TestFlight page shows **No Builds**. No build or review submission was uploaded.

Live readiness checks: no commerce functions are deployed; `commerceConfig/public`
does not exist; Firebase email auth is enabled but `passwordRequired` is true
(email-link sign-in still needs enabling); all four `/account/` Hosting pages
return 404. Secret Manager metadata reads returned HTTP 403, so secret existence
cannot be inferred from those requests. RevenueCat's API keys page explicitly
shows **No secret API keys**. The user is being guided to create a V1 server key
for the existing `/v1/subscribers` backend and save it as
`REVENUECAT_SECRET_API_KEY` in Google Cloud Secret Manager for project `eurotrex`.
Do not ask for it in chat or put it in a mobile configuration file.

The user prefers their ordinary Apple Account. TestFlight purchases automatically
use sandbox and can use that account; the separate Sandbox Apple Account is for
the direct development-install route or additional sandbox test controls.
The normal iPhone installation has not been changed during this preparation.

Latest retest: the RevenueCat public API confirms the expected mapping
`default → cyprus_e4 → cyprus_e4_offline`. SDK configuration and anonymous
customer lookup also pass. The native iOS 26.5 simulator still returns SDK error
23 because StoreKit cannot fetch the product details. Product price, purchase,
restore and entitlement delivery remain unverified. No transaction was attempted.
Allow Apple's documented metadata propagation window (up to one hour), confirm
the Paid Apps Agreement is Active, and use a physical iPhone sandbox test to
distinguish simulator limitations from App Store configuration. The previous
missing-product and package-identifier findings below have now been resolved.

The user connected the Apple app and supplied its public iOS SDK key. It is saved
only in ignored `mobile/commerce.local.json`; commerce remains disabled.

The real RevenueCat Flutter SDK ran in a disposable iOS 26.5 simulator:

- SDK configuration and anonymous customer lookup succeeded.
- Product lookup failed with SDK error 23 (`CONFIGURATION_ERROR`): no App Store
  products are registered for the offerings associated with this iOS app key.
- An independent RevenueCat offerings API read returned HTTP 200 with current
  offering `default` and an empty `packages` array, confirming this is not merely
  an Apple simulator product-fetch failure.

In RevenueCat, attach the **EuroTrex iOS/App Store** product `cyprus_e4_offline`
to package `cyprus_e4` in offering `default`, and to entitlement
`trail_cyprus_e4`. A Test Store product alone does not populate the Apple package.
Then rerun `mobile/integration_test/commerce_store_smoke_test.dart` as documented
in the integration-test README. Purchase, restore and paid entitlement delivery
have **not** been verified against Apple yet. No transaction was attempted and no
production sales switch was changed.

Retest later on 24 November: RevenueCat now returns `cyprus_e4_offline` in
`default`, under package `$rc_lifetime`. The app still expects custom package
`cyprus_e4`, so that package mapping must be aligned. Native iOS SDK configuration
and customer lookup passed again, but StoreKit returned no product details
(SDK error 23: none of the configured products could be fetched from App Store
Connect). Thus the missing RevenueCat Apple product mapping is resolved, while
package alignment and Apple product/price retrieval remain unverified. Check
the App Store Connect product configuration and allow new metadata to propagate;
a physical-device sandbox check is needed to distinguish simulator limitations
from Apple-side configuration. No purchase or restore was attempted. The opt-in
smoke test now reports available store packages/prices before asserting the app's
expected mapping, and static analysis of that test passed.

Create one project named **EuroTrex**, containing both store apps. Both the Apple bundle ID and Google package name are `com.eurotrex.e4`.

Start with RevenueCat's automatically provided **Test Store**, which does not charge real money:

| Item | Identifier | Purpose |
| --- | --- | --- |
| One-time product | `cyprus_e4_offline` | Cyprus E4 Offline Map |
| Entitlement | `trail_cyprus_e4` | Ownership of the Cyprus E4 offline map |
| Offering | `default` | App's map catalogue |
| Custom package | `cyprus_e4` | Groups the equivalent iOS/Android/Test Store products |

In Product catalog, create the product, attach it to the entitlement, then add it to the offering's custom package. Use a test price while the real price is undecided. Each additional trail needs its own product, entitlement and package; extend the catalogues in `commerce_config.dart` and `commerce-service.js` together.

Keep **Project settings → General → Restore behavior → Transfer to new App User ID**. This supports optional accounts and guest purchases. A restore or new purchase using an already-associated store account may transfer purchases. The app asks before explicit restore and never silently restores on sign-in or account switching.

### Connect real stores before store testing

1. In App Store Connect, create `cyprus_e4_offline` as a **Non-Consumable** in the existing EuroTrex app. Finish the paid-app agreements, tax/banking setup and product metadata. The earlier Apple account lock/agreement issues must be resolved if still present.
2. Connect that app in RevenueCat using the Apple In-App Purchase key and requested identifiers. Upload private credentials directly to RevenueCat. An App Store Connect API key can additionally permit product import.
3. In Google Play Console, create a **one-time product** with the same product ID. Configure its purchase option, availability and price. RevenueCat handles acknowledgment; do not consume this product.
4. Create a Google service account with the permissions in RevenueCat's current guide, give it access to the existing Play app and upload its JSON credentials directly to RevenueCat.
5. Import both products into RevenueCat. Attach both to `trail_cyprus_e4` and the `cyprus_e4` package in `default`.
6. Configure Apple server notifications and Google real-time notifications using RevenueCat's instructions. Configure sandbox testers/license testers and use TestFlight/Play internal testing on physical devices.

Public SDK keys belong in local build configuration. Secret RevenueCat API keys, webhook authorization secrets, Apple `.p8` keys and Google service-account JSON must never go in the app, Git or chat.

## Firebase email sign-in

Enable Authentication → Sign-in method → Email/Password → **Email link (passwordless sign-in)**. Add `eurotrex.firebaseapp.com` as an authorized domain and configure the email template/sender. Check the project's email sending quota before inviting testers.

The implementation uses Firebase Hosting links, not discontinued Firebase Dynamic Links:

- Continue URL: `https://eurotrex.firebaseapp.com/account/sign-in`
- Android app link: `https://eurotrex.firebaseapp.com/__/auth/links…`
- iOS associated domain: `applinks:eurotrex.firebaseapp.com`
- Register the Android debug/test and Play App Signing SHA-1/SHA-256 certificates in Firebase as applicable. Confirm assetlinks.json and Android domain verification on the installed store build.
- Enable Associated Domains for the existing Apple App ID and refresh provisioning. Confirm Firebase's apple-app-site-association matches the Apple team/bundle ID and real-device links open the app.
- Configure the Firebase Auth mobile-link domain for Hosting if this project still uses legacy links. Do not override Firebase's reserved `/__/auth/` handlers.

`FirebaseCustomerAuth` uses a named Firebase app (`eurotrexCustomers`). The default anonymous Firebase session remains responsible for incident drafts and uploads. No report owner UID is migrated during purchase sign-in/out.

The app stores only the pending email locally, never in the link URL. It accepts verified Hosting links, asks for the email to complete sign-in, and supports a fresh email link for account deletion. Cold/warm universal-link delivery still needs a real-device test with the configured live domain.

## Backend and Hosting activation

Deploy only after configuring the external services and reviewing the release checklist:

- Set Secret Manager values `REVENUECAT_SECRET_API_KEY` (RevenueCat API v1 secret with subscriber read/delete access) and `REVENUECAT_WEBHOOK_SECRET`.
- Set `REVENUECAT_APP_IDS` to the comma-separated RevenueCat app IDs belonging to this project, including the Test Store if testing it.
- Deploy the four new functions: `registerCommerceCustomer`, `deleteCommerceAccount`, `revenueCatWebhook`, `retryCommerceJobs`; deploy the updated Firestore rules. The functions region is `europe-west1`.
- Configure a RevenueCat webhook to the **actual returned URL** of `revenueCatWebhook`. Set its authorization header to `Bearer <REVENUECAT_WEBHOOK_SECRET>`. Subscribe to purchase, refund/cancellation, expiration and transfer events in both environments.
- Create the server-managed Firestore document `commerceConfig/public` with `salesEnabled: false`. Only turn it on after release validation. Pausing sales does not disable restores or existing ownership.
- Enable Firestore TTL on `commerceEvents.expiresAt`. Events are assigned a 30-day expiry; incomplete events and account-deletion jobs retry every 15 minutes. Monitor retry failures and backlog.
- Publish the prepared `commerce-hosting/account/` files on the project's default Firebase Hosting domain after merging them with any existing Hosting content. **Do not replace an existing Hosting deployment wholesale.** These pages supply sign-in help, purchase terms, privacy and external account deletion. Review the text against the final data handling before publication.
- Put `https://eurotrex.firebaseapp.com/account/delete/` in Google's account-deletion URL field once published. The page supports an emailed, ownership-verified request without the installed app; support must actually process those requests.

The server mirror is server-only for writes, owner-only for production reads, and separate for sandbox. It re-fetches RevenueCat ownership rather than trusting webhook arrival order. Guest-to-account linking explicitly registers/reconciles ownership. Durable event IDs, leases and fencing tokens handle duplicate/concurrent deliveries. Transfers refresh both previous and new owners, including payloads without an environment field. No webhook grants ERA/host roles.

Deletion requires a verified email and a sign-in less than five minutes old. It removes the RevenueCat customer, purchase-access records and customer Firebase account, with retries for partial failures. RevenueCat v1 DELETE HTTP 200 only queues deletion: the customer stays marked `deleting` until a later DELETE returns 404. Never use GET to verify deletion, because it can recreate the customer. The callable returns `{deleted: false, pending: true}` while queued; the app signs out and explains that deletion will finish automatically. The scheduled job retries every 15 minutes and retains the marker through remote or local cleanup failures. Only confirmed deletion and successful local cleanup return `{deleted: true, pending: false}`. It does not refund store payments or delete anonymous incident reports. Existing organisation/host accounts are protected from this hiker-only deletion path and routed to assisted deletion.

## Build configuration

Copy `mobile/commerce.example.json` to ignored `mobile/commerce.local.json`, then supply the appropriate **public SDK keys**. Keep `COMMERCE_ENABLED` false until setup is ready. `REVENUECAT_TEST_KEY` is used only outside release mode. Sandbox entitlements require explicit `REVENUECAT_ALLOW_SANDBOX: true` for test builds. Production mirrors never accept sandbox ownership.

Launch from `mobile/`, always including `--dart-define-from-file=env.local.json`, and add `--dart-define-from-file=commerce.local.json`. For normal live-Firebase debug runs, also include the existing `--dart-define-from-file=firebase-debug.local.json`. Never include debug App Check definitions in release builds.

The store catalogue and sale switch are required to complete checkout. Missing configuration fails closed for new paid downloads when commerce is enabled. With commerce disabled, current free-download behavior remains unchanged. Existing downloaded maps are not erased on sign-out, refund or an interrupted purchase. Online trail browsing, stages, lodging and incidents remain free.

## Validation and remaining release checks

Completed locally on 24 November 2026:

- Final Flutter analyzer: no issues. All 304 shared Flutter tests passed, including purchase/account logic, purchase-screen interaction, narrow layouts and localization coverage.
- Android debug build passed. iOS ARM simulator build passed through native integration testing. A generic dual-architecture simulator build failed in Mapbox's Intel compilation; it is not a validated Intel simulator artifact.
- Four native tests passed on each isolated Android/iOS simulator: paywall/restore confirmation, email UI, narrow-layout rendering, and real Firebase email-link auth against a demo emulator while preserving the report identity.
- Commerce model tests and Firestore-emulator checks passed for webhook authorization, duplicate handling, current ownership, sandbox separation, transfer, retry, deletion protections, and client-write denial.
- The other backend unit tests passed; existing integration cases requiring the full report-service emulator stack were skipped in the unit-only run.

Still required before enabling sales:

1. Actual RevenueCat Test Store checkout with the configured project, then Apple/Google sandbox checkout and restores on physical devices.
2. Guest purchase → email link; existing-account linking with a missing entitlement → explicit restore; same-account iPhone/Android access; different-account transfer and former-owner refresh.
3. Store pending/Ask to Buy, cancellation, already-owned purchases, app interruption/restart, refunds and delayed webhook delivery with the real services.
4. Live cold/warm email links, expired/mismatched links, resend limits, fresh-auth deletion and external deletion support.
5. Paid map download/re-download, airplane-mode use, restart, account switching, and a queued incident draft on the configured release candidate.
6. Confirm the final price. Update Apple App Privacy / Google Data Safety for actual Firebase/RevenueCat data collection; publish and verify the terms/privacy/deletion URLs. Supply reviewer instructions and accessible test content. The first Apple IAP must be submitted with the appropriate app version.

The temporary test simulators and Firebase emulators were removed/stopped. The normal Android and iOS apps were relaunched and their running processes verified. Commerce remains disabled in those normal builds.

## References

- https://www.revenuecat.com/docs/projects/configuring-products
- https://www.revenuecat.com/docs/projects/connect-a-store
- https://www.revenuecat.com/docs/projects/restore-behavior
- https://www.revenuecat.com/docs/service-credentials/creating-play-service-credentials
- https://firebase.google.com/docs/auth/flutter/email-link-auth
- https://firebase.google.com/docs/auth/android/email-link-migration
- https://firebase.google.com/docs/auth/ios/email-link-migration
