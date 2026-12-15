# Invoked by udev for one object, or by the activation service for existing
# objects. No polling, resets, unbinding, USB speed changes or global PCI policy.
set -uo pipefail
shopt -s nullglob
root=${NEKO5_USB_SYSFS_ROOT:-/sys}
mode=${1:-}
status=0

# Optional attributes are capability-dependent. Removal during hot-unplug is
# normal; a failed operation on a still-present attribute is not.
attribute() {
  local file=$1 expected=$2 write=${3:-$2} current
  [[ -e "$file" ]] || return 0
  if ! current=$(cat -- "$file" 2>/dev/null); then
    if [[ -e "$file" ]]; then
      printf 'USB policy: cannot read %s\n' "$file" >&2
      status=1
    fi
    return 0
  fi
  if [[ "$current" == "$expected" ]]; then
    return 0
  fi
  if [[ "$mode" == check ]]; then
    printf 'USB policy violation: %s = %s (expected %s)\n' "$file" "$current" "$expected" >&2
    status=1
  elif ! printf '%s\n' "$write" > "$file"; then
    if [[ -e "$file" ]]; then
      printf 'USB policy: cannot set %s to %s\n' "$file" "$write" >&2
      status=1
    fi
  fi
}

usb_device() {
  local d=$1
  attribute "$d/power/control" on
  attribute "$d/power/usb2_hardware_lpm" disabled 0
  # USB3 U1/U2 status is read-only. Check effective state independently of
  # the writable upstream-port permission (the kernel may reject a change).
  if [[ "$mode" == check ]]; then
    attribute "$d/power/usb3_hardware_lpm_u1" disabled
    attribute "$d/power/usb3_hardware_lpm_u2" disabled
  fi
}

hub_ports() {
  local p
  for p in "$1"/*-port*; do
    [[ -d "$p" ]] || continue
    attribute "$p/usb3_lpm_permit" 0
    attribute "$p/power/pm_qos_no_power_off" 1
  done
}

xhci_controller() {
  local d=$1
  [[ -r "$d/class" ]] || return 0
  [[ $(cat -- "$d/class") == 0x0c0330 ]] || return 0
  attribute "$d/power/control" on
}

case "$mode" in
  apply|check)
    hubs=("$root"/bus/usb/devices/usb[0-9]*)
    if ((${#hubs[@]} == 0)); then
      printf 'USB policy: no root hubs found under %s\n' "$root" >&2
      exit 1
    fi
    for d in "$root"/bus/pci/devices/*; do
      xhci_controller "$d"
    done
    for d in "$root"/bus/usb/devices/*; do
      if [[ -r "$d/idVendor" ]]; then
        usb_device "$d"
      else
        hub_ports "$d"
      fi
    done
    if [[ "$mode" == check && "$status" == 0 ]]; then
      printf 'USB runtime/link power policy: verified exposed attributes\n'
    fi
    ;;
  device|hub|controller)
    [[ $# == 2 && "$2" == "$root"/devices/* ]] || exit 2
    case "$mode" in
      device) usb_device "$2" ;;
      hub) hub_ports "$2" ;;
      controller) xhci_controller "$2" ;;
    esac
    ;;
  *)
    printf 'usage: neko5-usb-policy apply|check\n' >&2
    exit 2
    ;;
esac
exit "$status"
