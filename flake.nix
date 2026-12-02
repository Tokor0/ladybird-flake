{
  description = "Ladybird browser, tracking the latest upstream alpha release";

  # Prebuilt binaries from CI. Nix asks before using these unless the user
  # is trusted or accept-flake-config is set.
  nixConfig = {
    extra-substituters = [ "https://tokoro.cachix.org" ];
    extra-trusted-public-keys = [
      "tokoro.cachix.org-1:ELJbO4Qp3QtnUmo2TcIKf3bhkF4vzy5OXl2vCOkUK2k="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    # Pinned to a release tag. Bumped by .github/workflows/update.yml;
    # the tag also becomes the package version (read back from flake.lock).
    ladybird = {
      url = "github:LadybirdBrowser/ladybird/2026.48.2";
      flake = false;
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    let
      lock = builtins.fromJSON (builtins.readFile ./flake.lock);
      ladybirdVersion = lock.nodes.ladybird.original.ref;

      mkLadybird =
        pkgs:
        pkgs.callPackage ./package.nix {
          src = inputs.ladybird;
          version = ladybirdVersion;
        };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      perSystem =
        { pkgs, self', ... }:
        {
          packages = {
            ladybird = mkLadybird pkgs;
            default = self'.packages.ladybird;
          };

          # Render a page headlessly: catches helper processes that build but
          # crash at runtime (e.g. a dlopen()ed library that can't be found).
          checks.render =
            pkgs.runCommand "ladybird-render-test"
              {
                nativeBuildInputs = [
                  self'.packages.ladybird
                  pkgs.coreutils
                ];
                # The sandbox has no fonts; WebContent needs at least a default.
                FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.liberation_ttf ]; };
              }
              ''
                export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
                echo '<!doctype html><p id=x></p><script>x.textContent = "rendered by " + "ladybird"</script>' > page.html
                timeout 60 Ladybird --headless=text "file://$PWD/page.html" > out.txt 2> err.txt || true
                cat out.txt; tail -n 30 err.txt
                if grep -qE "crashed|Runtime error" err.txt; then echo "a helper process failed"; exit 1; fi
                grep -q "rendered by ladybird" out.txt
                touch $out
              '';

          apps.default = {
            type = "app";
            program = "${self'.packages.ladybird}/bin/Ladybird";
            meta.description = "Run the Ladybird browser";
          };

          formatter = pkgs.nixfmt;
        };

      flake.overlays.default = final: _prev: {
        ladybird = mkLadybird final;
      };
    };
}
