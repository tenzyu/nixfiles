# Parsec client settings

The Parsec feature installs the pinned XWayland launcher and desktop entry.
The launcher retains its SDL, GDK and Qt environment and working directory.
Parsec owns its writable configuration and controller mappings; Home Manager
does not create, modify, migrate or remove those files.

For a new installation, launch Parsec, configure hardware decoding, HEVC,
VSync and network/hardware warning overlays using its settings. The historical
preferences were hardware decoding on, HEVC on, VSync off and warnings on.
VSync off trades tearing for lower latency. Check decoder capability and actual
stream behavior. For the neko5 touchpad (06cb:83d7), unmap the spurious controller
in the app if necessary; do not replace other controller mappings.

Existing settings remain untouched. For historical configuration format,
mapping and recovery details, consult the [previous implementation and runbook](https://github.com/tenzyu/nixfiles/tree/377bb3e1d6e80174e19098e87d0413cb984ca5bb/assets/parsec-activation).
Use Parsec's supported settings UI; stop the application before any manual file
edit, retain a backup and do not overwrite an unknown configuration.
