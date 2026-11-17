# Silver quality tests

These ten tests use small, synthetic DataFrames. They check quality labels,
rule priority, quarantine splitting, threshold boundaries, empty inputs,
invalid SQL conditions, and YAML configuration. They read the project's
quality rules but do not call external sources or read/write project tables.
They do not test observation ingestion or the full Workflow.

## Run in Databricks

Pull the latest `pipeline_production` branch into your Databricks Git folder.
Create a temporary Python notebook at the repository root and run this cell.
The notebook working directory should be the repository root.

```python
from pathlib import Path
import sys
import unittest

repo_root = Path.cwd()
assert (repo_root / "silver" / "quality.py").is_file(), (
    "Run this from a notebook at the repository root."
)
sys.path.insert(0, str(repo_root / "tests"))

import test_quality

# Use the notebook's session, including when running on serverless compute.
test_quality.QualityTests.spark = spark

suite = unittest.defaultTestLoader.loadTestsFromModule(test_quality)
result = unittest.TextTestRunner(verbosity=2).run(suite)
if not result.wasSuccessful():
    raise RuntimeError("Silver quality tests failed")
```

PySpark is supplied by Databricks. If PyYAML is unavailable, install it with
`%pip install PyYAML` and restart Python before running the cell.

## Run locally

Requires Python 3.10+, Java 17, and dependencies installed in your environment:

```bash
python -m pip install "pyspark==3.5.7" PyYAML
python -m unittest discover -s tests -p 'test_*.py' -v
```

Run the commands from the repository root. Local tests create a small Spark
session and stop it afterward; notebook tests reuse the notebook session.
