# Use the same NAR-based store address as a static source file with this name
# and contents. Existing consumers can keep their source path after templating.
name: text:
builtins.path {
  path = builtins.toFile name text;
  inherit name;
}
