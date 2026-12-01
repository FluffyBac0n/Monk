# Incident workflow QA — 1 December 2026

## Result

The tested incident lifecycle passed on the website, backend, and native iOS and
Android simulators. The published website was also exercised against live
Firebase using two clearly labelled disposable incidents on the existing QA
trails. Both incidents and their associated data were removed afterward.

## Website checks

- Required-field validation; creation with coordinates and a stage.
- Private review, explicit public approval, withdrawal, forwarding, resolution,
  reopening, dismissal, and duplicate handling.
- Self-duplicates and cross-trail duplicates rejected.
- Fuzzy search, status/problem filters, empty results, and trail isolation.
- Activity modal and audit search; review drafts retained across tab switches.
- Photo upload, thumbnail and full-size view; downloaded HTML report includes
  the photo and description without the private review note.
- Copy incident URL and fit-trail interaction.

The complete workflow was exercised locally with Firebase emulators. The
published website additionally covered creation, public visibility on/off,
photos, forwarding, resolution, dismissal, activity, and cross-trail rejection.
Forwarding recorded the action only; no external email was sent.

## Mobile and backend checks

| Check | Result |
| --- | --- |
| Shared Flutter suite | 344 passed |
| Flutter analysis, including final changes | No issues |
| Affected Flutter tests after the provider seam | 23 passed |
| Backend incident/lifecycle/security suite | 11 passed; none skipped |
| Website report review/activity/search/clusters/map readiness/access/audit scripts | All 7 passed |
| Website TypeScript check | Passed |
| Native lifecycle, Cyprus and Germany, iOS | 2 passed |
| Native lifecycle, Cyprus and Germany, Android | 2 passed |
| Published website → live Firebase → iOS native map | Passed |
| Published website → live Firebase → Android native map | Passed |
| Mobile draft/photo/offline queue/upload/receipt, iOS and Android | 1 passed per platform |

Received incidents and private reviews stayed off the mobile map. Reviewed or
forwarded incidents appeared only with public display enabled. Withdrawing
approval, resolving, dismissing, or marking a duplicate removed the warning.
An already-open detail sheet closed when its warning was withdrawn. The camera
remained stable, and the other trail's listener did not receive the incident.
Public documents excluded contact details, reporter identity, photos, authority,
and private review notes.

## Changes retained

- Allowed the local Storage emulator on port 9199 in the development-only
  website CSP. Previously, local browser photo uploads timed out. The deployed
  security policy is unchanged.
- Added an injectable Firestore provider with the same production default, so
  native lifecycle tests can use an isolated Firebase app.
- Added `mobile/integration_test/incident_lifecycle_test.dart`, its emulator seed
  helper, and execution instructions in the integration-test README.

No website, backend, or store release was deployed during this QA run.

## Cleanup

Live synthetic references **E4-CY-00016** (QA North) and **E4-CY-00017** (QA South)
were removed, including their private reports, public projections, event/audit
records, and two uploaded photo objects. Exact report IDs and descriptions were
checked before deletion. Read-back confirmed the reports/projections were absent
and their Storage prefixes empty. Both QA trail incident lists showed zero
reports. Reference counters were left intact to avoid reusing identifiers.

Existing incidents, trails, accounts, and permissions were preserved. Local
emulator data is disposable and is discarded when the non-exported stack stops.
The local website and Firebase servers were stopped, the temporary Android
session and iOS device removed, and the normal iOS simulator app relaunched with
its existing configuration. Its home screen was visually confirmed.

## Limits

Native tests used synthetic routes, including a common coordinate fixture for
the two trail identifiers; they verify lifecycle/isolation rather than Germany's
route geography. Rendered native markers and detail content were checked, but
the detail sheet was opened programmatically rather than by a physical marker
tap. Physical-device camera capture and production device attestation were not
tested. Date-picker interaction and cluster controls were exercised, but the
final date-filter result and visual cluster expansion were not independently
confirmed end to end. Cluster behavior has automated website coverage.

Sanitized results and screenshots were collected under
`/private/tmp/eurotrex-incidents-20261201/`. Raw diagnostic logs may contain debug
credentials and should not be shared.

## Follow-up verification

- Clicking the cluster labelled “3” in the local incident workspace produced three individual Mapbox report buttons, each with the expected incident description.
- Three emulator reports straddled midnight in Cyprus. Selecting 1 December initially excluded the report received at exactly midnight. The website query and linked-report filter now use the same local calendar day as the picker. After the fix, the list included the midnight and daytime reports, excluded the previous evening’s report, and returned zero for 2 December. The date regression covers winter and summer UTC offsets. Website TypeScript, incident search, and clustering checks passed. The fix is local and awaits publication.
- Read-only comparison of all 21,219 ordered German route coordinates in Firestore with the source workbook found an exact match for every latitude and longitude.
- A native touch on a warning at a workbook coordinate near Hittisau opened its expected description on the iOS simulator and Android emulator. Withdrawing the warning closed the sheet. Camera assertions passed on both final runs. The first Android attempt selected an adjacent stage before opening the warning and changed the zoom. The successful Android case used a distinct warning at higher zoom. Selection priority for exactly overlapping icons remains unverified.
- Per request, physical-device camera capture and release-build Firebase App Check through Apple App Attest and Google Play Integrity remain deferred. All new website reports were confined to the non-exported emulator.
