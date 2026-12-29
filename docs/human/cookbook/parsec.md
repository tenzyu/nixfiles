# Parsec client settings

[Launcher selection](../../../modules/features/services/parsec.cases.nix) leaves configuration and controller mappings to Parsec.

Configure hardware decoding, HEVC, VSync and network/hardware warnings using the application's own settings. VSync off trades tearing for lower latency. Verify actual decoder capability and stream behavior. Do not overwrite controller mappings or credentials. Stop the application and back up its state before any manual configuration-file edit.
