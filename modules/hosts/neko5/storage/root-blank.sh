if ! test -e @root-blank; then
  entries=$(ls -A @root)
  test -z "$entries" || exit 1
  chmod 0755 @root
  btrfs subvolume snapshot -r @root @root-blank
fi
chmod 0700 @persist
