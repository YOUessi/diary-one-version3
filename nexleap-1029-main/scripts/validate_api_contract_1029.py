#!/usr/bin/env python3
"""Offline contract checks. Uses jsonschema if available; otherwise reports LIMITED mode.

No packages are installed and no external references or example URLs are fetched.
The fallback checks only explicitly supported keywords; it is not a metaschema validator.
"""
from __future__ import annotations
import argparse
import copy
import datetime as dt
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import re
import sys
from urllib.parse import urlsplit

REPO = Path(__file__).resolve().parents[1]
SCHEMA_PATH = REPO / "docs/API_CONTRACT_1029.json"
SCENARIOS_PATH = REPO / "docs/contract-fixtures-1029/order-and-counts.json"
ANNOTATIONS = {"$schema", "$id", "title", "description", "default", "examples", "$comment"}
KEYWORDS = {"type", "const", "enum", "$ref", "$defs", "required", "properties", "additionalProperties", "items", "minLength", "pattern", "minimum", "maximum", "format", "oneOf", "anyOf", "allOf", "if", "then", "else", "not", "minItems", "maxItems"}

class Invalid(ValueError):
    pass


def resolve(root, reference):
    if not reference.startswith("#/"):
        raise Invalid("Only in-document references are permitted")
    value = root
    for component in reference[2:].split("/"):
        value = value[component.replace("~1", "/").replace("~0", "~")]
    return value


def schema_audit(schema):
    refs, unsupported = [], []
    def walk(node, path="$schema"):
        if isinstance(node, bool):
            return
        if not isinstance(node, dict):
            raise Invalid(f"Non-object schema at {path}")
        for key in node:
            if key not in KEYWORDS | ANNOTATIONS and not key.startswith("x-"):
                unsupported.append(path + "." + key)
        if "$ref" in node:
            resolve(schema, node["$ref"])
            refs.append(node["$ref"])
        for key in ("properties", "$defs"):
            for name, child in node.get(key, {}).items():
                walk(child, f"{path}.{key}.{name}")
        for key in ("items", "additionalProperties", "if", "then", "else", "not"):
            if key in node:
                walk(node[key], path + "." + key)
        for key in ("oneOf", "anyOf", "allOf"):
            for index, child in enumerate(node.get(key, [])):
                walk(child, f"{path}.{key}[{index}]")
    walk(schema)
    if unsupported:
        raise Invalid("Fallback lacks schema keywords: " + ", ".join(unsupported))
    return len(refs)


def json_equal(a, b):
    # JSON booleans are not interchangeable with 0/1, unlike Python equality.
    if isinstance(a, bool) != isinstance(b, bool):
        return False
    return a == b


def matches_type(value, kind):
    return {
        "null": lambda: value is None,
        "boolean": lambda: isinstance(value, bool),
        "object": lambda: isinstance(value, dict),
        "array": lambda: isinstance(value, list),
        "string": lambda: isinstance(value, str),
        "integer": lambda: not isinstance(value, bool) and isinstance(value, (int, float)) and math.isfinite(value) and int(value) == value,
        "number": lambda: not isinstance(value, bool) and isinstance(value, (int, float)) and math.isfinite(value),
    }[kind]()


def check_format(value, kind):
    if kind == "date":
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
            raise ValueError("date shape")
        dt.date.fromisoformat(value)
    elif kind == "date-time":
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}[Tt]\d{2}:\d{2}:\d{2}(\.\d+)?([Zz]|[+-]\d{2}:\d{2})", value):
            raise ValueError("datetime shape")
        dt.datetime.fromisoformat(value.upper().replace("Z", "+00:00"))
    elif kind == "uri":
        # Deliberately limited: absolute URI syntax, not a full RFC3986 validator.
        if not urlsplit(value).scheme or re.search(r"\s", value):
            raise ValueError("absolute URI")
    else:
        raise Invalid("Unsupported format in fallback: " + kind)


def limited_validate(value, schema, root, path="$"):
    def fail(reason):
        raise Invalid(path + ": " + reason)
    if schema is True:
        return
    if schema is False:
        fail("false schema")
    if "$ref" in schema:
        limited_validate(value, resolve(root, schema["$ref"]), root, path)
    if "type" in schema:
        kinds = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(matches_type(value, kind) for kind in kinds):
            fail("type")
    if "const" in schema and not json_equal(value, schema["const"]):
        fail("const")
    if "enum" in schema and not any(json_equal(value, v) for v in schema["enum"]):
        fail("enum")
    def accepts(branch):
        try:
            limited_validate(value, branch, root, path)
            return True
        except Invalid:
            return False
    for keyword in ("oneOf", "anyOf", "allOf"):
        if keyword in schema:
            count = sum(accepts(branch) for branch in schema[keyword])
            if (keyword == "oneOf" and count != 1) or (keyword == "anyOf" and count == 0) or (keyword == "allOf" and count != len(schema[keyword])):
                fail(keyword)
    if "not" in schema and accepts(schema["not"]):
        fail("not")
    if "if" in schema:
        branch = "then" if accepts(schema["if"]) else "else"
        if branch in schema:
            limited_validate(value, schema[branch], root, path)
    if isinstance(value, dict):
        for key in schema.get("required", []):
            if key not in value:
                fail("required:" + key)
        for key, item in value.items():
            props = schema.get("properties", {})
            if key in props:
                limited_validate(item, props[key], root, path + "." + key)
            elif "additionalProperties" in schema:
                limited_validate(item, schema["additionalProperties"], root, path + "." + key)
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            fail("minItems")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            fail("maxItems")
        if "items" in schema:
            for index, item in enumerate(value):
                limited_validate(item, schema["items"], root, f"{path}[{index}]")
    if isinstance(value, str):
        if len(value) < schema.get("minLength", 0):
            fail("minLength")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            fail("pattern")
        if "format" in schema:
            try:
                check_format(value, schema["format"])
            except ValueError:
                fail("format:" + schema["format"])
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            fail("minimum")
        if "maximum" in schema and value > schema["maximum"]:
            fail("maximum")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    schema = json.loads(SCHEMA_PATH.read_text())
    ref_count = schema_audit(schema)
    has_full = importlib.util.find_spec("jsonschema") is not None
    if has_full:
        from jsonschema import Draft202012Validator, FormatChecker
        Draft202012Validator.check_schema(schema)
        validator = Draft202012Validator(schema, format_checker=FormatChecker())
        def check(document):
            errors = list(validator.iter_errors(document))
            if errors:
                raise Invalid(errors[0].message)
    else:
        def check(document):
            limited_validate(document, schema, schema)
    results = []
    for example in schema["x-examples"]:
        check(example["document"])
        results.append({"name": example["name"], "expected": "accept", "passed": True})
    scenarios = json.loads(SCENARIOS_PATH.read_text())
    for case in scenarios["scenarios"]:
        check(case["document"])
        payload = case["document"]["payload"]
        actual_chapters = [item["reference"]["chapterId"] for item in payload["chapters"]]
        actual_materials = [[item["mediaId"] for item in chapter["materials"]] for chapter in payload["chapters"]]
        if actual_chapters != case["expectedChapterOrder"] or actual_materials != case["expectedMaterialOrder"]:
            raise Invalid("Scenario fixture order changed: " + case["name"])
        results.append({"name": case["name"], "expected": "accept", "passed": True,
                        "chapters": len(actual_chapters), "materialsPerChapter": list(map(len, actual_materials)),
                        "meaning": "Schema accepts fixture and serialization preserves supplied order; native adapter/render proof is separate."})
    templates = {v["name"]: v["document"] for v in schema["x-examples"]}
    negatives = []
    for name, key, value in [("empty_upsert", "text", ""), ("whitespace_upsert", "text", " \n ")]:
        item = copy.deepcopy(templates["explicit_note_upsert"])
        item["payload"][key] = value
        negatives.append((name, item))
    for name, key, value in [("delete_with_text", "text", "Do not interpret me as a deletion"), ("delete_without_version", "expectedVersion", None)]:
        item = copy.deepcopy(templates["explicit_note_delete"])
        item["payload"][key] = value
        negatives.append((name, item))
    item = copy.deepcopy(templates["empty_day_is_explicit"])
    item["payload"]["calendarDate"] = "2026-02-30"
    negatives.append(("invalid_civil_date", item))
    item = copy.deepcopy(templates["empty_day_is_explicit"])
    item["payload"]["silentNewField"] = "must not silently accept"
    negatives.append(("unknown_wire_field", item))
    for name, document in negatives:
        try:
            check(document)
        except Invalid:
            results.append({"name": name, "expected": "reject", "passed": True})
        else:
            raise Invalid("Unexpected acceptance: " + name)
    for owner, field in [("DayTimeline", "chapters"), ("Chapter", "materials")]:
        node = schema["$defs"][owner]["properties"][field]
        if "maxItems" in node or "minItems" in node:
            raise Invalid("A UI list count became a product quota")
    report = {
        "schema": str(SCHEMA_PATH.relative_to(REPO)),
        "schemaSHA256": hashlib.sha256(SCHEMA_PATH.read_bytes()).hexdigest(),
        "scenariosSHA256": hashlib.sha256(SCENARIOS_PATH.read_bytes()).hexdigest(),
        "checkedAtUTC": dt.datetime.now(dt.timezone.utc).isoformat(),
        "python": sys.version.split()[0],
        "validatorMode": "jsonschema Draft202012Validator + FormatChecker" if has_full else "LIMITED zero-dependency keyword checks",
        "fullMetaschemaValidation": "passed" if has_full else "not_run_dependency_unavailable",
        "refsResolved": ref_count,
        "definitions": len(schema["$defs"]),
        "examples": len(schema["x-examples"]),
        "frontendScenarios": len(scenarios["scenarios"]),
        "negativeCases": len(negatives),
        "checks": results,
        "limits": ["No real API call, media read, device operation, or Xcode test is performed.",
                   "x-invariants and source/authorization/ACK semantics require adapter and integration acceptance.",
                   "Fallback URI/date-time checks are deliberately narrower than a complete standards validator; fallback is not Draft2020 metaschema validation.",
                   "Arbitrary lists are schema-valid; visual layout and service order still need native UI/adapter evidence."]
    }
    output = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(output)
    print(output, end="")

if __name__ == "__main__":
    main()
