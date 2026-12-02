# ERA Trail Dashboard

## Resizable workbench — 6 November 2026

Sites version 107 publishes the tested bottom workbench in place of task dialogs.
The map remains interactive while section details and incident review are open.
The workbench supports collapsed, standard and expanded sizes, pointer/keyboard
resizing, and remembered height. History has a dedicated workspace with Back to
map. Section fields use three columns; incident review uses two columns.

TypeScript and production build passed. Browser checks covered section switching,
collapse, drag resizing and incident-marker review using synthetic emulator data.
The site's custom audience and backend/mobile publication safeguards are unchanged.

## Map workspace — 6 November 2026

Sites version 106 replaces the permanent form pane with the main map, floating
upload/edit/layer controls, selection previews and spacious task dialogs.
Section metadata, verification, incident review and history open on demand.
The published alignment is an optional comparison layer. Mobile preparation
remains absent from the menu; backend publication gates are unchanged.

Dragging a line inserts a via point on its hit edge and reroutes between the
adjacent E4 anchors. It retains the same segment kind and section identity.
Moving a shared main-route endpoint also updates its adjoining main-route
junction. Alternatives stay independent. Tests cover sparse routes, untouched
geometry and shared junctions. Browser QA covered Mapbox dragging, undo, draft
save, section dialogs, incident review and a 390px viewport. TypeScript and
production builds passed. All test data remained in local emulators.

## Workspace layout update — 4 November 2026

Sites version 105 places section, incident and verification panels beside the
shared map. Section selection highlights and frames its geometry; section details
scroll independently while the desktop section list stays visible. Phones use a
section selector and Details / Map switch. History and Access fill the workspace
without the map. Mobile preparation is removed from the dashboard menu; backend
publication safeguards remain in place.

TypeScript, production build and browser checks passed. Checks covered section
switching, incident-marker selection, map-free History/Access and a 390px phone
viewport without horizontal overflow. Test data was confined to local emulators.

## Dashboard release — 2 November 2026

The section-based dashboard is deployed as Sites version 104. The ERA Firebase
functions are deployed in `europe-west1`. Site access settings were preserved;
no production route or mobile release pointer was changed during testing.

The left menu contains Overview, Sections, Incidents, Verification, History and
role-gated Access and Mobile preparation. Route editing and existing incident
review share one map. Uploads accept multiple GPX, GeoJSON or coordinate-JSON
files, retain their originals and provenance, and create separately verifiable
sections. Map dragging uses Mapbox walking directions; numeric editing and
undo/redo remain available.

Section-schema-1 revisions separate route verification from mobile preparation:

- ERA verifies individual sections or the selected country's complete route.
  Route geometry and source changes invalidate affected attestations; authority
  and section-order changes invalidate whole-route verification. Unchanged
  section attestations survive a new draft.
- Missing elevation and gaps between sections do not block ERA verification.
  EuroTrex administrators prepare stages, elevation and linked-route decisions.
  The existing mobile format requires continuous main-route geometry, so gaps
  still block mobile publication. No line is fabricated across a section gap.
- Mobile publication requires an approved route and saved EuroTrex preparation,
  rechecks the full release validation, and atomically updates the release
  pointer. Existing immutable release and mobile-reader contracts are preserved.
- A verified route can be downloaded as GPX with section boundaries, source
  attribution and route-verification metadata. Open the file as a JOSM reference
  layer and review existing OSM ways/relations before manually uploading. Direct
  OSM OAuth upload is not included.
- History searches authorized server-side audit records and offers older pages.
  Access distinguishes trail responsibilities from EuroTrex publication rights.

Validation: TypeScript and production builds passed; backend model, permissions,
rules and publication-flow checks passed; all 246 Flutter tests passed. Browser
checks covered multi-file import, section/country verification, GPX download,
Mapbox dragging, manual edits and undo, incident selection, mobile-preparation
blocking and 390px navigation. Testing used synthetic emulator data. Native
device/simulator tests and mobile-store releases were not performed.

The only mobile source change adds missing verification translations found by
the regression suite. Existing installed mobile builds remain unchanged.

## Earlier implementation reference

Implemented on `codex/era-trail-management` in the workspace and nested website repository.
Production rollout was explicitly approved on 25 October 2026 and is deployed. All eight Firestore indexes are confirmed READY.

## Workspace and permissions

`/era` replaces Trail Reports in navigation. `/trail-reports` redirects to `/era`.
The existing verified-email sign-in and portal styling are reused. Trail selection controls
Incidents, Trail Data, Verification, Published Versions, Audit Log and Access.

EuroTrex administrators confirm organisations and assign trail scope. Organisation
administrators manage verified accounts within that scope. Editor, verifier, incident
manager and viewer roles are independent. Existing incident assignments remain valid
and can be revoked from Access. Organisation suspension and role revocation remove access.

## Revisions and releases

- `eraOrganisations/{id}`: confirmed organisation, active state and permitted trail IDs.
- `eraMembers/{uid}`: organisation and roles per trail. Client writes are denied.
- `eraWorkspaces/{trailId}`: latest draft revision ID.
- `eraWorkspaces/{trailId}/revisions/{id}`: immutable content reference, hashes,
  source, contributors, base release, validation summary and workflow state.
- `era-private/{trailId}/{revisionId}/`: original GeoJSON and revision payload in
  Storage. Only authorised callable functions read these private objects.
- `trails/{trailId}/releases/{releaseId}`: complete immutable public release manifest,
  with route chunks, stages, markers and included excursion/detour snapshots below it.
  Staged children remain unreadable until their manifest is published.
- `trails/{trailId}.publishedReleaseId`: atomic pointer to the active complete release.
- `eraAudit/{eventId}`: immutable server audit entries, queried by trail.

Each save creates a new revision and checks the expected latest revision. The original
upload is retained with its SHA-256 hash. The editor supports map point selection,
movement/insertion, numeric coordinates/elevation, point removal, segment reversal and
reordering, explicit endpoint snapping, main/alternative classification, undo/redo and
unsaved-change warnings. Alternative segments remain in private revisions; published
main-route readers consume the validated main alignment.

Validation rejects unsupported geometry, invalid coordinates, duplicates, long missing
legs and disconnected main segments. It flags major distance/geographic changes.
For legacy revisions, missing main-route elevation blocks submission: supply elevation-enriched GeoJSON and
record its source. Automatic third-party terrain enrichment is not implemented.

Stage IDs, services and accommodation links are retained. Existing stage/route-marker
locations are projected onto the proposed geometry. Managers can place missing pins,
select a leg at crossings and confirm off-route stops. Geometry edits clear connection
confirmations. Distances/elevation metrics are recalculated. Excursion/detour anchors and
route-dependent comparisons are recalculated; unresolved branches must be corrected or
explicitly excluded from the release. Exclusion preserves source records.

Legacy workflow: draft → submitted → changes requested or approved → published.
Contributors cannot approve or publish their revision, including EuroTrex administrators.
Content is frozen at submission. Publication rechecks content/trail-record hashes, current
permissions, organisation state, latest revision, approval and the base release. The active
pointer changes only after all release documents are prepared. Rollback requires a reason
and expected current pointer and restores a previously approved complete release.

## Incidents and audit

Organisation incidents record origin, creator, trail/release, map-selected or numeric
location, observation date, category, passability, priority, optional stage and up to three
photos. Photo uploads are retryable, backend-normalised and checked with SHA-256; mobile
MD5 manifests remain supported. Creation does not publish a warning. Review includes an
explicit public-warning checkbox. Public projections exclude identities, contact details,
notes and photos. Existing incident review, forwarding, resolution and histories remain.

Hiker drafts retain the device's route release, including offline submissions. Older app
builds remain supported. Incidents keep their original coordinates/release after changes.
Successful changes and audit entries commit together. Private photo reads require incident-manager access and do not create audit entries. Audit
filters cover date, user, action and record, with older-event loading. No outbound messages
are sent by the workflow.

## Website and mobile readers

The website's route/map/itinerary readers resolve a release before reading compatible
geometry and stages. Cache keys include the release ID. Trails without releases retain
legacy data paths.

Mobile stages/elevation watch one shared release snapshot. Downloads check chunk order,
counts, coordinates, distances and stage positions before committing geometry, stages,
release ID and provenance in one SQLite transaction. Failed downloads preserve the previous
complete dataset. Excursion/detour readers use the locally activated release. Stage cache
keys include the trail ID, with migration of existing data. Published trails appear in the
library; selected trail IDs propagate to data, maps, incidents and offline map regions.
Saved itineraries retain trail/release IDs; changed-release plans prompt for a new plan
instead of silently recalculating. Trail information shows source and verifying organisation.

Distributed mobile builds retain their legacy reader. The updated mobile code must be
installed/released before those devices consume the new releases. Native distribution
was not part of this implementation run.

## Verification — 25 October 2026

- Website TypeScript and production build passed.
- Flutter analysis and all 245 shared tests passed.
- 15 backend/model/security cases passed across the main suite and targeted legacy-rule
  rerun, covering validation, stable IDs, related routes, approval, stale writes, publication,
  rollback, organisation photos, warning publication, revocation and private-data boundaries.
- Legacy host approval rules passed.
- Existing website access, itinerary and geometry-cache regression scripts passed.
- Browser QA using isolated demo-eurotrex data verified sign-in, trail selection, revision
  editing/save/submission, contributor approval denial and organisation incident creation.
- No native simulator/device run or mobile store distribution was performed. The final offline-map/cache checks also passed.

The original workbook's recorded Desktop path is no longer present. Existing portal
components/styles and retained workbook-derived copy were used as the design references.
Public editorial copy and database statistics were preserved.

## Production activation

The user explicitly approved production rollout on 25 October 2026 after automatic
approval review requested confirmation. All 15 callable/scheduled functions deployed
successfully to `eurotrex` in `europe-west1`. Firestore rules and both additional index
definitions were deployed, preserving all six existing indexes.

The website was published with owner-only access preserved:

- URL: https://eurotrex.andreasmic332452.chatgpt.site/era
- Website source: `e900f8dd2d3a845c76f44482dc4bd2eb4f6f65a6`
- Deployment: `appgdep_6addbd8ce0c0819184c95e94d6519112` (succeeded).
- Saved version: `appgprj_6a99c4a0be9c8191af329ab9c4eaa1ed~appgver_d1c184b76b3c81919c06ee8401606250`.
- Archive: `output/era/era-site.tar.gz`.

Live checks confirmed the ERA page loads and the currently signed-in account is correctly
shown as having no assigned trails. Unauthenticated requests to `getEraAccess` and
`saveEraRevision` return HTTP 401. No test fixtures or trail revisions were published.

The Firebase CLI reported an automatic build-image cleanup warning after all function
operations succeeded. It does not affect deployment; no existing cloud images were deleted
manually. All eight indexes, including `eraAudit` and `releases`, were subsequently confirmed READY.

Configure the real organisation and its initial administrator in Access.
Use separate editor/verifier accounts for the Cyprus pilot. Missing elevations and unresolved
stage/related-route connections remain publishing blockers until the team resolves them.

## ERA tab styling — 25 October 2026

Replaced the pill-style navigation with the existing Explore Trails tab strip classes:
sand background, separators, flat labels and the blue active underline. The strip uses
horizontal scrolling on narrow screens. Tab switching and unsaved-change confirmation
are preserved. TypeScript and the production build passed; live checks confirmed tab
selection, a 3 px active underline, square corners and no page overflow.

Published privately with owner-only access preserved. Website source:
`ff35585e695b709e05d3103c225729b4da291013`; deployment:
`appgdep_6addbffc8bb481919c319a5042f3650e` (succeeded).

## Header and organisation access UX — 25 October 2026

Removed the ERA WORKSPACE eyebrow from the workspace and ERA sign-in screen. The trail
selector now sits to the left of the horizontally scrolling tabs, and the repeated role
summary is removed. Incident creation uses a labelled, circular plus control; expanding
the form changes it to a close control.

Access now has an organisation overview and a separate member list scoped to the selected
organisation and trail. Organisation IDs are generated internally rather than entered by
the user. Organisation and member forms open only when adding/editing, member responsibilities
have concise explanations, and removal has a clear confirmation that focuses Cancel.
Unsaved form changes are guarded when changing trail, tab or organisation. Existing server
permission checks are unchanged.

TypeScript and the production build passed. Isolated browser QA verified selector placement,
no page overflow, plus/close behaviour, organisation creation, member addition/edit/removal,
and removal-confirmation focus. The live page confirms the workspace label and role summary
are absent. Test accounts and organisation records were confined to demo-eurotrex emulators.

Published privately with owner-only access preserved. Website source:
`95865545b3e5e7e0a5097eff08875ff4642bbf88`; deployment:
`appgdep_6addf38aef148191be9a6961500e8d95` (succeeded).

## Integrated navigation and visible incident map — 25 October 2026

The trail selector now uses a flat tab appearance within the shared navigation strip,
with matching height, typography and separators. The Trail Management heading uses
the existing yellow section rule and Title Case. The incident map opens automatically
and stays visible; a circular incident-creation control occupies the former map-toggle
position in the filter panel. Incident creation remains scoped to the ERA workspace.

TypeScript, whitespace checks and the production build passed. Isolated emulator browser
QA verified the dropdown, matching selector/tab heights, no page overflow, plus/close
behaviour, and successful incident creation while the main map remained visible. Route
geometry and the incident were synthetic demo-eurotrex fixtures only. The live page
confirmed the corrected heading; its signed-in account has no assigned trails.

Published privately with owner-only access preserved. Website source:
`5f1ba53c085782011c1d37c06af51813d8e2d11a`; deployment:
`appgdep_6addf9e66dac81919263d4927122b4ae` (succeeded).

## Status-linked map and concise tab content — 25 October 2026

Removed repeated Trail Data, Verification, Published Versions and Audit Log headings,
and the redundant Organisation & access title. Named sections and useful subheadings
remain. Both incident and route maps place Fit trail inside the map and their legends
below it. Route fitting also supports the published line when no draft is present.

Incident markers now use the existing status-badge palette and include status in their
accessible labels and tooltips. Selection keeps the status colour. The bottom legend
filters the map and report list through the same state as the Status selector; selecting
the current legend entry or All statuses clears the status filter.

TypeScript, whitespace checks and the production build passed. Browser QA on isolated
demo-eurotrex fixtures verified all six status colours, legend-to-selector and
selector-to-legend synchronisation, filtered marker/list counts, marker selection,
bottom legend placement, in-map Fit trail controls, no horizontal page overflow, and
removal of repeated titles across all ERA tabs. No live incident data was modified.

Published privately with owner-only access preserved. Website source:
`40858582b9f8ca7138d7d187c39ed940dc196717`; deployment:
`appgdep_6addfe887ed08191b1dfff770aad6a87` (succeeded).

## Mobile fit control and visual status selector — 25 October 2026

Fit trail is now an icon control below the zoom buttons on the right, aligned to their
width. It reuses the exact Material fit_screen_rounded glyph used by the Flutter app.
The incident legend retains only the trail name and line swatch; status buttons and the
selection helper caption are removed. Status-selector choices use the same warning
symbol and palette as map markers, and the selected control border reflects the status.
Filtering still updates the map and incident list together.

TypeScript, whitespace and production-build checks passed. Browser QA confirmed right
alignment below zoom, colour equality between the selected status icon and its marker,
a single matching filtered marker/report, legend removal, no overflow and working Fit.

Downloaded the unmodified Cyprus E4 GeoJSON through Waymarked Trails' route download:
https://hiking.waymarkedtrails.org/#route?id=2376091&type=relation
The source identifies Cyprus as E4 rather than the requested E5. The export contains
five MultiLineString features and 23,234 two-dimensional points (551,807 bytes), with
OpenStreetMap attribution/licence in its metadata. File: output/era/cyprus-e4-waymarked.geojson.

The actual browser upload and Save & validate revision were tested only in the loopback
demo-eurotrex trail. The saved draft has 23,232 normalised points and 601.8 km; validation
correctly flags missing elevation, gaps before segments 4/5, a leg over 5 km, and the
synthetic fixture's unconfirmed stage connections. No live route was imported or released.

Published privately with owner-only access preserved. Website source:
`9567409ee283f041e6ea3cd786319983d9e3a01e`; deployment:
`appgdep_6ade02058af481918922f58c365f022d` (succeeded).

## Map-control edge alignment — 25 October 2026

Matched Fit trail to the installed Mapbox zoom controls at 32 × 32 px, preserving
their right inset and a 10 px gap below the zoom group. Browser measurements confirmed
zero difference at both left and right edges; the production build passed.
Website source: `f9721d9fc35ace1d7448db2579cfc6cddbbb5043`; private deployment
`appgdep_6ade0388ee808191aa103501b5e76021` succeeded with owner-only access preserved.

## Neutral All statuses option — 25 October 2026

Gave the All statuses icon an explicit neutral palette so it cannot inherit the selected
status's colour from the selector wrapper. Browser QA with Received selected confirmed
a grey All statuses option and yellow Received trigger/option/map marker. TypeScript,
whitespace and production-build checks passed. Website source:
`9489f4f7cd9bb864acf43a708b34d79a65bfb3d6`; private deployment
`appgdep_6ade08f6bf28819190e891478a14e32a` succeeded with owner-only access preserved.

## Single-tab trail editing (25 October 2026)

Trail Data now contains the existing trail map, GPX upload, point editing and save
in one view. The separate Verification and Published Versions tabs are removed.
Review/publish and revision/release history remain collapsed within Trail Data;
existing independent-verifier permissions and publication rules are unchanged.
Opening Trail Data loads the published route, preserving altitude when available.
Editors can drag a selected point, enter coordinates/elevation, insert/delete
points, undo/redo, and save a draft. Current trail and latest saved changes can be
selected without leaving the tab. GPX track segments and routes are supported,
including XML namespaces, optional elevations and provenance. GeoJSON remains
supported. Invalid coordinates/XML are rejected; file/point limits are enforced.
Distance totals exclude gaps between sections. Concurrent revision/release changes
block saving over newer data. Unsaved edits disable review/publish actions.

Validation: TypeScript, route cache regression, editable-geometry tests and source
whitespace checks passed. Browser QA against demo-eurotrex verified current-route
loading, coordinate edits, map dragging, undo/redo, save/reopen with altitude,
invalid GPX rejection, multi-section GPX and the 23,234-point/five-section Cyprus E4
test GPX. Missing elevations remain blank. The 611px layout has no horizontal
overflow. All browser mutations used the emulator; no production route was changed.
Build/package succeeded. Site source: 8a8f2dc54d1c9fc83e322b89038deea22b92ed41.
Owner-only deployment succeeded: appgdep_6ade53cc0180819187d120341128cc4d.

## Streamlined controls and loading (27 October 2026)

Renamed ERA Login to Login across the public/portal navigation and account screen.
Trail Management now shows only its heading: the organisation subtitle and
EuroTrex administrator badge are removed. Removed the public-warning checkbox
and choice-related copy from incident review; existing warning visibility is
preserved when an incident is updated.

Trail Data has a single integrated map toolbar with compact Upload GPX/Edit points
actions. Save appears only for unsaved changes. Undo/redo and point insertion are
contextual; point fields appear only in edit mode. Review and history remain
collapsed. The editor preloads selected-trail geometry and uses a session cache
keyed by account, release and geometry version. Access changes invalidate it.
The map uses the editor's reference geometry instead of downloading it again;
view mode creates no point-marker collection, and selecting a point no longer
rebuilds the whole GeoJSON source. The geometry-only getEraRevision mode performs
the same permission checks but skips review-context loading and validation.
Full review loads on expansion; save and publish continue to validate server-side.
Saving no longer immediately downloads/revalidates the same payload again.

Audit Log has one search bar across stored event fields, names/emails, action,
record and notes, with readable local/ISO dates and timestamp variants. It supports
accent-insensitive matching, misspellings/transposed letters and combined terms.
Numeric tokens are not typo-matched. Search covers the loaded event history;
Load older events extends that history without additional filter controls.

Validation: TypeScript, source whitespace checks, route cache regression, editable
geometry tests, fuzzy-search/cache-isolation tests, and full ERA emulator flow
passed (including geometry-only permission denial, independent approval, stale
writes, rollback and revocation). Browser QA checked Login naming, no header badge,
compact edit/save/undo/redo, lazy review, GPX upload/save/reopen of 23,234 points,
fuzzy email/date search, exact time search, no-match results and removal of the
incident publication checkbox. The 611px layout has no horizontal overflow. Only
synthetic emulator records were modified. Production function update is limited
to getEraRevision; security rules and production trail data were not changed.
Site source: 6325a6ab32ac6667e50fdff9ca17a3e311965fa7.
Production getEraRevision update succeeded. Firebase reported a non-blocking build-image
cleanup warning after deployment. Owner-only website deployment succeeded:
appgdep_6ae0bd1aad208191bd11ce2dbab0b39d.

## Stage editing and role-based approval (28 October 2026)

Trail Data now includes stage creation and editing (name, description, coordinates,
map placement and connection checks) alongside GPX upload and point editing.
Stage edits are stored with the revision payload, validated server-side, merged
with existing stage metadata and published in the immutable release. Existing
stage IDs and services are retained. Uploading GPX preserves the stage draft and
requires connection checks against the new route.

Approval now follows the assigned trail permission: editors without the verifier
role submit for approval; verifiers can approve valid drafts or submissions,
including their own changes. This replaces the previous independent-contributor
restriction. Publishing remains a separate action with validation, stale-revision
checks, trail-scoped permission checks and audit history.

Validation completed: TypeScript, production build, eight model tests, editable
route/cache regressions, emulator integration flow and Firestore rules tests.
Browser QA added and edited a stage, saved it, approved it as its authorised
author, published and reopened it, and imported a GPX while retaining all three
stages. Only emulator records were used for functional tests.

Production saveEraRevision, getEraRevision and transitionEraRevision updates
succeeded. Firebase reported its existing non-blocking build-image cleanup
warning. Site source: 9281c1134bef92d55c41e65f3c9ec4084a0527f3.
Owner-private deployment succeeded: appgdep_6ae256bee9308191ba312ed5027b5bc8.

## Responsible-member verification (29 October 2026)

This replaces the earlier administrator-based approval model. ERA member
organisations remain responsible for the route alignment and status in their
country/section; importing data does not establish verification.

- `setEraTrailAuthority` records the active responsible organisation, country and
  scope on a trail record, with an audit event. Assignment is an explicit admin
  action after responsibility has been established; existing organisations are
  **not** automatically promoted. The scope describes the entire geometry in that
  trail record. Different authorities require separate country/section records;
  arbitrary sub-route authority boundaries are not implemented.
- Assigned organisation administrators manage editors, verifiers and incident
  managers. EuroTrex admin status alone cannot verify, publish or restore routes.
  Verification requires an explicit verifier role in the currently responsible,
  active, trail-assigned organisation.
- Draft provenance stores `sourceType` (`member_organisation`, `community`, `other`,
  or legacy `unknown`), source description/link and attribution. A GPX upload must
  be classified by its editor; no OSM upload is required. Source links are references,
  not an automatic connector or data import from the linked system.
- Flow: save draft -> submit for verification -> organisation verifies -> publish.
  Authorised verifiers may verify their own drafts. Automatic geometry checks are
  separate from the organisation's attestation to all eight Article 7 criteria,
  recorded under `era-e-path-article7-2024-09`. This is not LQT certification or
  an ERA field inspection, and does not grant use of an ERA certification logo.
- A verification records the organisation, country/scope, verifier identity,
  server timestamp, exact revision/payload hash and criteria. Every new saved
  draft starts with `verification: null`; the current published version remains
  available while changes are reviewed. Publication rechecks permissions, scope,
  payload and context. A changed authority/scope requires a new verified draft.
- Releases retain provenance and the verification snapshot. Existing publications
  remain usable but legacy `approveBy` / `verifyingOrganisationName` fields alone
  do not establish organisation verification. Legacy approved drafts must be
  saved again with provenance and verified before publication. Rollback restores
  the historical verification attached to that exact release; it does not create
  a new verification or reset its date.
- Website and mobile trail information show source separately from organisation
  verification. Mobile cached metadata is upgraded on the next successful sync;
  offline legacy metadata is never displayed as verified by the updated app.
- Incidents retain their existing trail-scoped workflow, report release ID,
  assigned managers and hiker status feedback. Reports do not automatically revoke
  a route's verification or imply that the whole route is currently safe.

No live organisation is assigned, no live trail is attested and no live route is
published as part of this code rollout. Real authority and verifier assignments
must be recorded in Access before the next route publication. Mobile source changes
require a subsequent app build/distribution to reach installed apps.

Validation: 11 ERA model/flow/rules tests passed against local Firebase emulators,
including generic-admin denial, wrong-organisation denial, missing/partial
attestation denial, immutable community provenance, fresh verification after
edits, changed-scope publication denial, legacy approval denial and revoked
access. Three mobile release tests and focused Flutter analysis passed. Website
TypeScript, production build, route editing/cache tests and public-guide regression
checks passed. Browser QA exercised the criterion gate, verification and publication
on an emulator-only fixture; screenshot: output/era/organisation-verification-preview.png.

Production rollout completed 29 October 2026: Firestore rules and
`getEraAccess`, `setEraTrailAuthority`, `saveEraRevision`,
`transitionEraRevision`, `rollbackEraRelease` in codebase `trail-reports`.
Firebase reported successful deployment with its existing non-blocking build-image
cleanup warning. Website source commit `d27e184a9d771567849d0799cd84d49152a1a2c4`;
Sites deployment `appgdep_6ae39d3873b08191a0f9313f2908ce57` succeeded with owner-only
access preserved. Archive: output/era/era-organisation-verification-site.tar.gz.

Final website follow-up completed 30 October 2026: corrected the duplicate React
key when switching to Access. TypeScript and production build passed again.
Source commit: ed7cb069b026ad134459f6d95df2e6160b5e7486.
Sites deployment: appgdep_6ae4228d0b1c8191b7c2df1d7a042b4c (succeeded).
Archive: output/era/era-organisation-verification-final-site.tar.gz.

## Incident publication recovery — 13 November 2026

The compact inline incident redesign in `Plan trail dashboard redesign` was left
unpublished when that run hit its usage limit. Live version 125 was still source
4281d7d2ca4d0f4c01c6b5dfa9c735ed37c17c6e. Rechecked TypeScript, report review,
incident search, map-readiness regressions and the production build, then published
source 0dc0019a6bc5afd12fe7ddf2b026e0c07bc829a2 with owner-only access preserved.
Deployment appgdep_6af755219c1881919579eca6c80e242a succeeded.
Archive: output/era/inline-incidents-site.tar.gz.
The browser reached ChatGPT's account chooser, but further UI control failed with
`browser.user is unavailable`; a signed-in live screenshot was not obtained.
