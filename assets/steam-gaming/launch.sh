exec gamemoderun gamescope \
  --backend "${GAMESCOPE_BACKEND:-sdl}" \
  --steam --rt -f \
  -W "${GAMESCOPE_WIDTH:-1366}" \
  -H "${GAMESCOPE_HEIGHT:-768}" \
  -r "${GAMESCOPE_REFRESH:-60}" \
  -- steam "$@"
