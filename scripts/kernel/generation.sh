# Source with a private backend, an optional previous seed and a codec command.
export CCACHE_COMPILERCHECK=content
export CCACHE_REMOTE_STORAGE="file://$1|update-mtime=true"
seed=$2
if [[ $seed == /neko5-seed && -d /neko5-last ]]; then
    seed=/neko5-last
fi
echo "Kernel cache source: $seed"
"${@:3}" inherit "$seed" "$1"
