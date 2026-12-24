# Lessons from earlier repairs

Short, general facts that would have saved time. Not a log of incidents.

- Nix cannot open this repository from a session in CI, because the command sandbox puts
  placeholder files into the checkout and `.git`. `nix.sh` works around it by running Nix in a
  copy of the flake. Do not try to repair `.git`.
- Missing downloads and missing dependencies stop the build within two minutes, at the configure
  step or early in the compile. Fix those before starting to wait for a full build.
- Upstream patches some of its vcpkg libraries (`Meta/CMake/vcpkg/overlay-ports/*/*.diff`). An
  undeclared function from a library that is already in `package.nix` usually comes from there.
