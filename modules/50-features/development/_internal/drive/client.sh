set -euo pipefail
umask 077
drive_request() {
  curl -q --noproxy '*' --fail --silent --show-error --unix-socket /run/neko-drive/sandbox.sock "$@"
}
case "$1" in
  list) drive_request http://localhost/v1/files ;;
  put) drive_request --upload-file "$2" http://localhost/v1/files ;;
  get)
    sha=${2#sha256:}
    [[ $sha =~ ^[a-f0-9]{64}$ ]]
    tmp=$(mktemp -- "$(dirname -- "$3")/.drive.XXXXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    drive_request "http://localhost/v1/files/$sha/content" >"$tmp"
    actual=$(sha256sum <"$tmp")
    [[ ${actual%% *} == "$sha" ]] || { echo 'SHA-256 mismatch' >&2; exit 1; }
    ln -T -- "$tmp" "$3"
    ;;
  *) echo 'neko-drive list | put FILE | get SHA256 NEW_PATH' >&2; exit 2 ;;
esac
