#!/usr/bin/env bash
set -euo pipefail
script=$1
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export NEKO5_USB_SYSFS_ROOT=$root
mkdir -p "$root"/bus/{usb,pci}/devices "$root"/devices
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
link() { ln -s "$root/devices/$1" "$root/bus/$2/devices/$1"; }
expect() { [[ $(cat "$1") == "$2" ]] || { echo "unexpected $1: $(cat "$1")" >&2; exit 1; }; }

# Root and downstream hubs, an arbitrary USB2 device and a non-xHCI PCI device.
for h in '2-0:1.0' '2-1:1.0'; do
  put "$root/devices/$h/$h-port1/usb3_lpm_permit" u1_u2
  put "$root/devices/$h/$h-port1/power/pm_qos_no_power_off" 0
  link "$h" usb
done
for d in usb2 2-1 2-1.4 1-3; do
  put "$root/devices/$d/idVendor" ffff
  put "$root/devices/$d/power/control" auto
  link "$d" usb
done
put "$root/devices/1-3/power/usb2_hardware_lpm" enabled
put "$root/devices/0000:00:14.0/class" 0x0c0330
put "$root/devices/0000:00:14.0/power/control" auto
link '0000:00:14.0' pci
put "$root/devices/0000:00:02.0/class" 0x030000
put "$root/devices/0000:00:02.0/power/control" auto
link '0000:00:02.0' pci

if bash "$script" check; then echo 'accepted unsafe initial policy' >&2; exit 1; fi
bash "$script" apply
for h in '2-0:1.0' '2-1:1.0'; do
  expect "$root/devices/$h/$h-port1/usb3_lpm_permit" 0
  expect "$root/devices/$h/$h-port1/power/pm_qos_no_power_off" 1
done
for d in usb2 2-1 2-1.4 1-3; do expect "$root/devices/$d/power/control" on; done
expect "$root/devices/1-3/power/usb2_hardware_lpm" 0
expect "$root/devices/0000:00:14.0/power/control" on
expect "$root/devices/0000:00:02.0/power/control" auto
# Fake sysfs does not implement the kernel's 0 -> "disabled" readback.
put "$root/devices/1-3/power/usb2_hardware_lpm" disabled
put "$root/devices/2-1/power/usb3_hardware_lpm_u1" disabled
put "$root/devices/2-1/power/usb3_hardware_lpm_u2" enabled
if bash "$script" check; then echo 'missed enabled U2' >&2; exit 1; fi
put "$root/devices/2-1/power/usb3_hardware_lpm_u2" disabled
bash "$script" check
bash "$script" apply
expect "$root/devices/1-3/power/usb2_hardware_lpm" disabled

# Hotplug hub interface (no assumption about vendor, depth or port number).
put "$root/devices/2-1.2:1.0/2-1.2-port7/usb3_lpm_permit" u2
bash "$script" hub "$root/devices/2-1.2:1.0"
expect "$root/devices/2-1.2:1.0/2-1.2-port7/usb3_lpm_permit" 0
put "$root/devices/1-4.3/power/control" auto
bash "$script" device "$root/devices/1-4.3"
expect "$root/devices/1-4.3/power/control" on
put "$root/devices/0000:01:00.0/class" 0x0c0330
put "$root/devices/0000:01:00.0/power/control" auto
bash "$script" controller "$root/devices/0000:01:00.0"
expect "$root/devices/0000:01:00.0/power/control" on
# Device removed before udev action executes.
bash "$script" device "$root/devices/removed"
echo 'USB policy fixture tests passed'
