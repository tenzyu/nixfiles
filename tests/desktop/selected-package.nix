{
  lib,
  home,
}: name:
lib.findFirst (p: lib.getName p == name)
(throw "Missing selected desktop package: ${name}")
home.home.packages
