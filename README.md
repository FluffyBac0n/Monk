# EuroTrex Firestore Importer

Python project for reading E-path workbooks, normalizing trail data, and writing it to Firestore with deterministic document IDs.

The project is designed to run locally first, while keeping the import logic separated so it can later be wrapped by a Firebase/Google Cloud Function.

## Firestore Shape

```text
trails/cyprus-e4
trails/cyprus-e4/stages/{stageId}
trails/cyprus-e4/lodgings/{lodgingId}
trails/cyprus-e4/routeMetadata/main
trails/cyprus-e4/routeChunks/{chunkId}
trails/cyprus-e4/routeMarkers/{stageId}
trails/cyprus-e4/excursions/{excursionId}
trails/cyprus-e4/excursions/{excursionId}/routeChunks/{chunkId}
trails/cyprus-e4/detours/{detourId}
trails/cyprus-e4/detours/{detourId}/routeChunks/{chunkId}
trails/cyprus-e4/imports/{importId}
```

Route chunks are only a transport/storage format. The mobile app can fetch all chunks ordered by `chunkIndex`, expand each chunk's flat `points` array using `pointStride`, and cache the full route locally for offline map and elevation rendering.

In the workbook's `Excursions` sheet, each route begins on a row containing its
`Excursion ID`, `Route Type`, and `Anchor Type`. Its following GPS rows leave
those metadata cells empty until the next excursion begins. `Anchor Stage` is
required only for a `stage` anchor.

In the `Detours` sheet, each one-way alternative begins with `Detour ID` and
`Detour Name`; following GPS rows leave both fields empty. The importer projects
the first and last GPS points onto the E4, derives the replaced trail section,
compares distance/elevation/walking time, and identifies the affected stages.

## Setup

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -e ".[dev,functions]"
```

## Local Dry Run

This reads the workbook and writes a JSON import preview without connecting to Firestore.

```bash
eurotrex-import
```

The default workbook path is:

```text
data/Cyprus_E4_Data_v4 - Cleaned.xlsx
```

Each workbook must use the sheet name `STAGES`. Name files using
`<Country>_<E-path>_Data_<version>.xlsx` (cleanup suffixes are allowed), for example
`Germany_E4_Data_v1 - Cleaned.xlsx`. The importer derives `Germany E4`, country
`Germany`, and document ID `germany-e4` from that filename. Multiword countries
can use spaces or underscores. Unrecognised filenames are rejected rather than
defaulting to Cyprus. `--trail-id` or an exported `EUROTREX_TRAIL_ID` overrides only
the document ID; leave these unset to infer it from the filename.

```bash
eurotrex-import --workbook 'data/Germany_E4_Data_v1 - Cleaned.xlsx' --validate
```

## Firestore Import

Create a Firebase service account JSON file and point the importer to it:

```bash
export GOOGLE_APPLICATION_CREDENTIALS=/absolute/path/service-account.json
eurotrex-import --commit
```

Or use `.env`:

```text
GOOGLE_APPLICATION_CREDENTIALS=/absolute/path/service-account.json
FIREBASE_PROJECT_ID=your-project-id
```

Then:

```bash
eurotrex-import --commit
```

By default, the importer uses `set()` with stable document IDs, so rerunning it updates the same Firestore documents rather than creating duplicates.

If rows were removed or their IDs changed, use `--prune` to remove stale generated
documents after the new data has been written successfully:

```bash
eurotrex-import --workbook '/absolute/path/Germany_E4_Data_v2.xlsx' --commit --prune
```

Pruning automatically validates the workbook and refuses to run when validation
fails. It applies to `stages`, `lodgings`, `routeChunks`, `routeMarkers`,
`routeMetadata`, `excursions`, `detours`, and their nested `routeChunks`. Import
audit history under `imports` is always preserved. Run a
separate `--validate` dry run and review the reports before using `--commit --prune`
against production.

## Validation Report

Generate a human-readable report and a JSON report before writing to any database:

```bash
eurotrex-import --validate
```

Outputs:

```text
outputs/validation-report.md
outputs/validation-report.json
outputs/import-preview.json
```

The report checks counts, duplicate IDs, lodging-to-stage links, route chunk
continuity, route distance ordering, route marker links, excursion anchors,
detour endpoint connections, and coverage metrics such as how many lodgings have
GPS coordinates.

## Firestore Emulator Test

Install Firebase CLI tooling if it is not already available:

```bash
pnpm install
```

Start the local emulator:

```bash
pnpm run emulators
```

In another terminal, write the transformed workbook data into the emulator:

```bash
eurotrex-import --commit --emulator --validate
```

Then open the Emulator UI:

```text
http://127.0.0.1:4000
```

This uses the same Firestore write code as production, but targets `127.0.0.1:8080` instead of the real database.

## Function-Friendly Entry Point

The callable import logic lives in:

```text
src/eurotrex_importer/importer.py
```

The optional HTTP-style function wrapper lives in:

```text
src/eurotrex_importer/function_entry.py
```

For production automation, prefer uploading the workbook to Cloud Storage and triggering a Cloud Function or Cloud Run job with the file path.
