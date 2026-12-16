# Source with a private backend, an optional previous seed and a codec command.
export CCACHE_COMPILERCHECK=content
export CCACHE_REMOTE_STORAGE="file://$1|update-mtime=true"
"${@:3}" inherit "$2" "$1"
