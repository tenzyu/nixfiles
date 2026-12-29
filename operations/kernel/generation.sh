# Source with a private backend, an optional previous seed and a codec command.
export CCACHE_COMPILERCHECK=content
kernelSeed=$2
if [[ -n ${kernelManual:-} && -d $kernelManual ]]; then
    kernelSeed=$kernelManual
    kernelShared=
fi
if [[ -n ${kernelShared:-} && -r $kernelShared/index ]]; then
    export CCACHE_REMOTE_STORAGE="file://$kernelShared/raw|read-only"
    echo "Kernel cache: shared read-only backend"
else
    kernelShared=
    export CCACHE_REMOTE_STORAGE="file://$1|update-mtime=true"
    echo "Kernel cache source: $kernelSeed"
    "${@:3}" inherit "$kernelSeed" "$1"
fi
