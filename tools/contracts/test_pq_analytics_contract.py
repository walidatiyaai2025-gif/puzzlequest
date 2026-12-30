"""Client/server analytics taxonomy parity contract.

Parses (never executes) the PHP service, the Dart queue, and the
taxonomy doc, and asserts they describe the exact same closed
allowlist: event names, property names/shapes, and per-event
properties. Run: python3 -m pytest tools/contracts/test_pq_analytics_contract.py
or plain: python3 tools/contracts/test_pq_analytics_contract.py
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PHP = (ROOT / "PuzzleQuest_Code/backend/app/Services/GameplayAnalytics.php").read_text()
DART = (ROOT / "PuzzleQuest_Code/Game/lib/core/gameplay_analytics.dart").read_text()
DOC = (ROOT / "docs/qa/PQ_ANALYTICS_TAXONOMY.md").read_text()

PII_NAMES = {"email", "name", "device_id", "advertising_id", "phone",
             "location", "latitude", "longitude", "ip", "username"}


def _block(text, start_marker, end_marker):
    start = text.index(start_marker)
    end = text.index(end_marker, start)
    return text[start:end]


def _quoted(text):
    return re.findall(r"'([a-z][a-z0-9_]*)'", text)


def php_events():
    return _quoted(_block(PHP, "const EVENTS", "];"))


def php_properties():
    block = _block(PHP, "const PROPERTIES", "];")
    return dict(re.findall(r"'([a-z_]+)'\s*=>\s*'([^']+)'", block))


def php_event_properties():
    block = _block(PHP, "const EVENT_PROPERTIES", "\n    ];")
    return {name: _quoted(props) for name, props in
            re.findall(r"'([a-z_]+)'\s*=>\s*\[([^\]]*)\]", block)}


def dart_events():
    return _quoted(_block(DART, "allowedEvents", "};"))


def dart_id_properties():
    return set(_quoted(_block(DART, "_idProperties", "};")))


def dart_int_properties():
    block = _block(DART, "_intProperties", "};")
    return {name: (int(lo), int(hi)) for name, lo, hi in
            re.findall(r"'([a-z_]+)':\s*\((\d+),\s*(\d+)\)", block)}


def dart_enum_properties():
    block = _block(DART, "_enumProperties", "\n  };")
    return {name: set(_quoted(values)) for name, values in
            re.findall(r"'([a-z_]+)':\s*\{([^}]*)\}", block)}


def dart_event_properties():
    block = _block(DART, "eventProperties", "\n  };")
    return {name: _quoted(props) for name, props in
            re.findall(r"'([a-z_]+)':\s*(?:<String>)?\{([^}]*)\}", block)}


def test_event_names_match_client_server():
    assert set(php_events()) == set(dart_events())
    assert len(php_events()) == len(set(php_events()))


def test_property_names_and_shapes_match():
    php = php_properties()
    dart_ids = dart_id_properties()
    dart_ints = dart_int_properties()
    dart_enums = dart_enum_properties()
    assert set(php) == dart_ids | set(dart_ints) | set(dart_enums)
    for name, shape in php.items():
        if shape == "id":
            assert name in dart_ids, name
        elif shape.startswith("int:"):
            _, lo, hi = shape.split(":")
            assert dart_ints[name] == (int(lo), int(hi)), name
        elif shape.startswith("enum:"):
            assert dart_enums[name] == set(shape[5:].split(",")), name
        else:
            raise AssertionError(f"unbounded/unknown shape {name}: {shape}")


def test_per_event_properties_match_and_are_allowlisted():
    php = php_event_properties()
    dart = dart_event_properties()
    assert set(php) == set(php_events())
    assert {k: set(v) for k, v in php.items()} == \
           {k: set(v) for k, v in dart.items()}
    known = set(php_properties())
    for event, props in php.items():
        assert set(props) <= known, event
        assert len(props) <= 8, event  # server payload bound


def test_no_pii_property_names():
    assert not (set(php_properties()) & PII_NAMES)


def test_taxonomy_doc_covers_every_event_and_property():
    for name in php_events() + list(php_properties()):
        assert f"`{name}`" in DOC, name


if __name__ == "__main__":
    for fn in [v for k, v in sorted(globals().items())
               if k.startswith("test_")]:
        fn()
        print(f"ok {fn.__name__}")
