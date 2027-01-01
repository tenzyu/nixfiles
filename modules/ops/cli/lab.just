set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list lab

validate_name := '[[ $1 =~ ^[a-zA-Z]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]'

# Ephemeral agent instances use the enrolled restricted remote directly.
launch name image="images:debian/13":
    @{{validate_name}} && [[ -n $2 && $2 != -* ]]
    @incus launch "$2" "lab:$1" --ephemeral

# Stopping an ephemeral instance deletes it; export evidence first.
stop name:
    @{{validate_name}}
    @incus stop "lab:$1"

# List the enrolled lab project only.
list:
    @incus list lab:

# Find an image fingerprint before launch.
images query:
    @[[ -n $1 && $1 != -* ]]
    @incus image list images: "$1"

# Run a command in the named lab guest.
exec name +command:
    @{{validate_name}}
    @name=$1; shift; incus exec "lab:$name" -- "$@"

# Copy one file into a lab guest.
push name source destination:
    @{{validate_name}}
    @[[ -f $2 && -n $3 ]]
    @incus file push -- "$2" "lab:$1/$3"

# Export evidence before stopping a guest.
pull name source destination:
    @{{validate_name}}
    @[[ -n $2 && -n $3 ]]
    @incus file pull -- "lab:$1/$2" "$3"
