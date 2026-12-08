"""Check that the built App Intent still exposes all three widget editors."""

import argparse
import json
from pathlib import Path


EDITOR_FIELDS = {
    "systemSmall": ("smallPresetID", {"smallTopic", "theme", "showUID", "smallMetric"}),
    "systemMedium": ("mediumPresetID", {"mediumTopic", "theme", "showUID", "metricOne", "metricTwo", "metricThree"}),
    "systemLarge": ("largePresetID", {"theme", "moduleOne", "moduleTwo", "moduleThree"}),
}
LEGACY_PARAMETERS = {"source", "smallPreset", "mediumPreset", "largePreset"}
METADATA_PATH = Path("Contents/Resources/Metadata.appintents/extract.actionsdata")
# App Intents encodes the comparisons in extract.actionsdata as integer tags.
EQUAL_TO = 2
HAS_NO_VALUE = 8


def summary_fields(configuration):
    if "actionSummary" in configuration:
        return set(configuration["actionSummary"]["wrapper"].get("otherParameterIdentifiers", []))
    if "switchStatement" in configuration:
        cases = configuration["switchStatement"]["wrapper"]["cases"]
        return set().union(*(summary_fields(case["configuration"]) for case in cases))
    if "whenClause" in configuration:
        clause = configuration["whenClause"]["wrapper"]
        return summary_fields(clause["when"]) | summary_fields(clause["otherwise"])
    return set()


def validate_metadata(data):
    intent = data["actions"]["ToolboxWidgetIntent"]
    parameters = {parameter["name"] for parameter in intent["parameters"]}
    missing_legacy = LEGACY_PARAMETERS - parameters
    if missing_legacy:
        raise ValueError("missing legacy parameters: " + ", ".join(sorted(missing_legacy)))

    switch = intent["actionConfiguration"]["switchStatement"]["wrapper"]
    if switch["parameterIdentifier"] != "system.widgetFamily":
        raise ValueError("widget editor must switch on system.widgetFamily")
    families = [case for case in switch["cases"] if not case["isDefaultCase"]]
    by_family = {case["value"]["string"]["value"]: case["configuration"] for case in families}
    if len(families) != len(EDITOR_FIELDS) or by_family.keys() != EDITOR_FIELDS.keys():
        raise ValueError("missing or duplicate widget family cases")

    for family, (preset, fields) in EDITOR_FIELDS.items():
        wrapper = by_family[family]["whenClause"]["wrapper"]
        direct = wrapper["otherwise"]["whenClause"]["wrapper"]
        condition = direct["condition"]
        unset = wrapper["condition"]
        if (preset not in parameters or unset["parameterIdentifier"] != preset
                or unset["comparisonOperator"] != HAS_NO_VALUE):
            raise ValueError(f"{family} is missing the unset {preset} condition")
        if (condition["parameterIdentifier"] != preset
                or condition["comparisonOperator"] != EQUAL_TO
                or condition.get("value", {}).get("string", {}).get("value") != "direct"):
            raise ValueError(f"{family} is missing the direct settings condition")
        if not ({preset} | fields) <= summary_fields(direct["when"]):
            raise ValueError(f"{family} is missing direct settings fields")
        if summary_fields(direct["otherwise"]) != {preset}:
            raise ValueError(f"{family} must keep the preset picker available")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundles", type=Path, nargs="+")
    for bundle in parser.parse_args().bundles:
        try:
            validate_metadata(json.loads((bundle / METADATA_PATH).read_text(encoding="utf-8")))
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
            parser.exit(1, f"{bundle.name}: invalid widget metadata: {error}\n")
        print(f"{bundle.name}: verified widget editor metadata")


if __name__ == "__main__":
    main()
