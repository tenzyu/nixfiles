# nixfiles CLI verification map

Start with [Launch and Doctor](../SKILL.md#launch). Use the same reviewed
revision throughout. Each linked recipe describes what the operator sees.
Run every command in a selected recipe and retain each evidence directory.

| Change under review | Recipe |
| --- | --- |
| Root help, recipe groups or kernel entry points | [Command discovery](discovery.md) |
| Workload names, image enumeration or operator fixtures | [Image discovery](images.md) |
| PR selection, check registration or default build coverage | [CI and validation](validation.md) |

This map covers the operator CLI. Desktop sessions, running services and
host activation have separate [runbooks](../../../../docs/human/README.md).
