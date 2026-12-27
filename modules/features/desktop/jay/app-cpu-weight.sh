# Only active application scopes in the ordinary user app.slice are eligible.
rows=$(systemctl --user list-units --type=scope --state=active --no-legend --plain --full --no-pager 'app-*.scope') || {
  rofi -e 'Could not list application scopes.'
  exit 1
}
units=()
while read -r unit _; do
  [[ $unit == app-*.scope ]] || continue
  [[ $(systemctl --user show --property=Slice --value "$unit") == "$scope_slice" ]] || continue
  units+=("$unit")
done <<< "$rows"
if ((${#units[@]} == 0)); then
  rofi -e "No active application scopes in $scope_slice."
  exit 0
fi
selected=$(printf '%s\n' "${units[@]}" | rofi -dmenu -i -no-custom -format s -p 'Application scope') || exit 0
valid=false
for unit in "${units[@]}"; do
  if [[ $selected == "$unit" ]]; then valid=true; break; fi
done
[[ $valid == true ]] || exit 1
current=$(systemctl --user show --property=CPUWeight --value "$selected") || exit 1
choice=$(printf '%s\n' 'Background (25)' 'Normal (100)' 'Priority (400)' | rofi -dmenu -no-custom -format s -p "CPUWeight: $current") || exit 0
case "$choice" in
  'Background (25)') weight=25 ;;
  'Normal (100)') weight=100 ;;
  'Priority (400)') weight=400 ;;
  *) exit 1 ;;
esac
# Recheck the chosen scope after the second menu; never retarget another unit.
if [[ $(systemctl --user show --property=Slice --value "$selected") != "$scope_slice" || $(systemctl --user show --property=ActiveState --value "$selected") != active ]]; then
  rofi -e "The selected application scope is no longer active in $scope_slice."
  exit 1
fi
if ! systemctl --user set-property --runtime "$selected" "CPUWeight=$weight"; then
  rofi -e 'Could not change CPUWeight for the selected scope.'
  exit 1
fi
