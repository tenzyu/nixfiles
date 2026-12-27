"""Validate emitted TOML against the schema from the exact packaged Jay source."""
import json
import sys
import tomllib
from pathlib import Path

from jsonschema import Draft202012Validator

schema = json.loads(Path(sys.argv[1]).read_text())
validator = Draft202012Validator(schema)
for filename in sys.argv[2:]:
    settings = tomllib.loads(Path(filename).read_text())
    # The upstream schema permits some unknown keys. Root keys must also be
    # known; Jay otherwise logs warnings rather than rejecting typos.
    unknown = set(settings) - schema["$defs"]["Config"]["properties"].keys()
    if unknown:
        raise ValueError(f"{filename}: unknown root fields: {sorted(unknown)}")
    validator.validate(settings)
    print(f"PASS {filename}")
