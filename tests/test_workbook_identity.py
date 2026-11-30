from __future__ import annotations

import json
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest
from openpyxl import Workbook

from eurotrex_importer.cli import main
from eurotrex_importer.function_entry import import_trail_http
from eurotrex_importer.importer import run_import
from eurotrex_importer.workbook import build_import_payload, trail_identity_from_filename


@pytest.mark.parametrize(
    ("filename", "expected"),
    [
        ("Cyprus_E4_Data_v4 - Cleaned.xlsx", ("cyprus-e4", "Cyprus E4", "Cyprus")),
        ("Germany_E4_Data_v1 - Cleaned.xlsx", ("germany-e4", "Germany E4", "Germany")),
        ("United_Kingdom_E2_Data_v1.xlsx", ("united-kingdom-e2", "United Kingdom E2", "United Kingdom")),
        ("germany-e4.xlsx", ("germany-e4", "Germany E4", "Germany")),
        ("Germany E11 Data v2.xlsx", ("germany-e11", "Germany E11", "Germany")),
    ],
)
def test_filename_identity(filename, expected):
    assert trail_identity_from_filename(Path(filename)) == expected


@pytest.mark.parametrize("filename", ["workbook.xlsx", "E4.xlsx", "Germany_Data_v1.xlsx", "_E4.xlsx"])
def test_ambiguous_filename_is_rejected(filename):
    with pytest.raises(ValueError, match="Cannot determine trail name/country"):
        trail_identity_from_filename(Path(filename))


def write_workbook(path: Path) -> Path:
    book = Workbook()
    stages = book.active
    stages.title = "STAGES"
    stages.append([f"column {i}" for i in range(19)])
    stages.append([1, 0, 0, "Start", 0, 0, 0, 100] + ["N"] * 11)
    stages.append([2, 0, 1, "Finish", 1, 0, 0, 100] + ["N"] * 11)
    book.create_sheet("LODGING").append([f"column {i}" for i in range(20)])
    route = book.create_sheet("Map & Elevation")
    route.append(["lat", "lng", "altitude", "distance", "reverse", "stage"])
    route.append([47, 12, 100, 0, 1, "Start"])
    route.append([47, 12.01, 100, 1, 0, "Finish"])
    book.save(path)
    book.close()
    return path


@pytest.mark.parametrize("country", ["Cyprus", "Germany"])
def test_dry_run_uses_stages_sheet_and_filename_without_connecting_to_firestore(
    tmp_path, monkeypatch, country
):
    def forbidden_client(**kwargs):
        pytest.fail("Dry run must not connect to Firestore")

    monkeypatch.setitem(
        sys.modules,
        "eurotrex_importer.firestore_writer",
        SimpleNamespace(get_firestore_client=forbidden_client, write_import_payload=forbidden_client),
    )
    path = write_workbook(tmp_path / f"{country}_E4_Data_v1.xlsx")
    original = path.read_bytes()
    preview = tmp_path / "preview.json"
    result = run_import(workbook_path=path, output_path=preview, validate=True)
    payload = json.loads(preview.read_text())
    assert result["dryRun"] is True
    assert result["validationOk"] is True
    assert result["trailId"] == payload["trailId"] == f"{country.lower()}-e4"
    assert payload["trail"]["id"] == result["trailId"]
    assert result["trailName"] == payload["trail"]["name"] == f"{country} E4"
    assert result["country"] == payload["trail"]["country"] == country
    assert result["stageCount"] == 2
    assert path.read_bytes() == original


def test_explicit_id_keeps_filename_metadata(tmp_path):
    path = write_workbook(tmp_path / "Germany_E4_Data_v1.xlsx")
    payload = build_import_payload(path, trail_id="custom-german-section")
    assert payload.trailId == payload.trail["id"] == "custom-german-section"
    assert payload.trail["name"] == "Germany E4"
    assert payload.trail["country"] == "Germany"


def test_cli_infers_germany_instead_of_defaulting_to_cyprus(tmp_path, monkeypatch, capsys):
    path = write_workbook(tmp_path / "Germany_E4_Data_v1.xlsx")
    monkeypatch.delenv("EUROTREX_TRAIL_ID", raising=False)
    monkeypatch.setattr(sys, "argv", ["eurotrex-import", "--workbook", str(path),
                                      "--output", str(tmp_path / "preview.json")])
    main()
    assert json.loads(capsys.readouterr().out)["trailId"] == "germany-e4"


def test_http_entry_infers_germany_instead_of_defaulting_to_cyprus(tmp_path):
    path = write_workbook(tmp_path / "Germany_E4_Data_v1.xlsx")
    request = SimpleNamespace(get_json=lambda silent: {"workbookPath": str(path)})
    result, status = import_trail_http(request)
    assert status == 200
    assert result["dryRun"] is True
    assert result["trailId"] == "germany-e4"
