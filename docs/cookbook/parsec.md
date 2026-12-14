# Parsec client settings

The optional Parsec feature (not selected on neko5) installs the pinned XWayland launcher and desktop entry.
The launcher retains its SDL, GDK and Qt environment and working directory.
Parsec owns its writable configuration and controller mappings; Home Manager
does not create, modify, migrate or remove those files.

Configure hardware decoding, HEVC, VSync and network/hardware warnings using the application's own settings. VSync off trades tearing for lower latency. Verify actual decoder capability and stream behavior. Do not overwrite controller mappings or credentials. Stop the application and back up its state before any manual configuration-file edit.
