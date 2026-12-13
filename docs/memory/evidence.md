# Evidence

| Claim | Required proof |
| --- | --- |
| Declared | Commit, file, option, condition |
| Evaluated | Target and successful evaluation |
| Built | Derivation, output and build receipt |
| Tested | Revision, environment, expected and actual result |
| Observed | Host, running generation, timestamp, unit or functional result |
| Accepted | Required outcomes, regression checks and recovery evidence |

A build does not prove activation. A fixture does not prove physical hardware behavior. A past observation does not establish current state. Approval is independent of all evidence classes.

Keep failed runs and contradictory observations in PR/CI history, not current operating guides. Mark untested behavior as unknown. See [agent instructions](../../AGENTS.md).
