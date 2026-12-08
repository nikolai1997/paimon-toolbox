import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "script"))

from validate_widget_metadata import validate_metadata


def summary(*fields):
    return {"actionSummary": {"wrapper": {"otherParameterIdentifiers": list(fields)}}}


def when(condition, matching, otherwise):
    return {"whenClause": {"wrapper": {
        "condition": condition, "when": matching, "otherwise": otherwise,
    }}}


def family(name, preset, *editor_fields):
    picker = summary(preset)
    mode = when(
        {"parameterIdentifier": preset, "comparisonOperator": 2, "value": {"string": {"value": "direct"}}},
        summary(preset, *editor_fields),
        picker,
    )
    return {"isDefaultCase": False, "value": {"string": {"value": name}},
            "configuration": when({"parameterIdentifier": preset, "comparisonOperator": 8}, picker, mode)}


def fixture():
    cases = [
        family("systemSmall", "smallPresetID", "smallTopic", "theme", "showUID", "smallMetric"),
        family("systemMedium", "mediumPresetID", "mediumTopic", "theme", "showUID", "metricOne", "metricTwo", "metricThree"),
        family("systemLarge", "largePresetID", "theme", "moduleOne", "moduleTwo", "moduleThree"),
        {"isDefaultCase": True, "configuration": summary()},
    ]
    parameters = ["source", "smallPreset", "mediumPreset", "largePreset",
                  "smallPresetID", "mediumPresetID", "largePresetID"]
    return {"actions": {"ToolboxWidgetIntent": {
        "parameters": [{"name": name} for name in parameters],
        "actionConfiguration": {"switchStatement": {"wrapper": {
            "parameterIdentifier": "system.widgetFamily", "cases": cases,
        }}},
    }}}


def family_cases(data):
    return data["actions"]["ToolboxWidgetIntent"]["actionConfiguration"]["switchStatement"]["wrapper"]["cases"]


class WidgetMetadataTests(unittest.TestCase):
    def test_valid_editor_configuration(self):
        validate_metadata(fixture())

    def test_rejects_extracted_condition_without_direct_literal(self):
        data = fixture()
        direct = family_cases(data)[0]["configuration"]["whenClause"]["wrapper"]["otherwise"]
        direct["whenClause"]["wrapper"]["condition"].pop("value")

        with self.assertRaisesRegex(ValueError, "systemSmall.*direct"):
            validate_metadata(data)

    def test_rejects_missing_family_even_when_a_default_exists(self):
        data = fixture()
        family_cases(data).pop(2)

        with self.assertRaisesRegex(ValueError, "widget family"):
            validate_metadata(data)

    def test_rejects_wrong_direct_comparison(self):
        data = fixture()
        direct = family_cases(data)[1]["configuration"]["whenClause"]["wrapper"]["otherwise"]
        direct["whenClause"]["wrapper"]["condition"]["comparisonOperator"] = 3

        with self.assertRaisesRegex(ValueError, "systemMedium.*direct"):
            validate_metadata(data)

    def test_rejects_missing_legacy_parameter(self):
        data = fixture()
        data["actions"]["ToolboxWidgetIntent"]["parameters"].pop(0)

        with self.assertRaisesRegex(ValueError, "legacy parameters"):
            validate_metadata(data)

    def test_packaging_validates_both_shipped_bundles(self):
        package = (ROOT / "script/package_dmg.sh").read_text(encoding="utf-8")
        self.assertIn('validate_widget_metadata.py" "$APP_BUNDLE" "$EXTENSION_BUNDLE"', package)
