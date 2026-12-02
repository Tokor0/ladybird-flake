# ladybird-flake

A Nix flake that builds the latest **alpha release** of the
[Ladybird](https://ladybird.org) browser, kept current automatically.

nixpkgs packages an unstable snapshot that lags behind upstream; this flake
pins the newest [release tag](https://github.com/LadybirdBrowser/ladybird/releases)
instead and moves to new ones on its own.

## Usage

```sh
nix run github:Tokor0/ladybird-flake
```

As an input:

```nix
{
  inputs.ladybird.url = "github:Tokor0/ladybird-flake";

  # NixOS
  environment.systemPackages = [ inputs.ladybird.packages.${pkgs.system}.default ];
  # or: nixpkgs.overlays = [ inputs.ladybird.overlays.default ];
}
```

Supported systems: `x86_64-linux`, `aarch64-linux`.

## How updates work

- The `ladybird` input in `flake.nix` points at a release tag
  (`github:LadybirdBrowser/ladybird/<tag>`). The package version is read back
  from that tag in `flake.lock`.
- `package.nix` needs **no hashes** per release: Rust crates come from upstream's
  `Cargo.lock`, and the extra sources upstream pins itself (pdf.js, LLVM libc
  headers, FFmpeg headers) are fetched with the versions and hashes read from
  upstream's `vcpkg.json` and CMake files.
- `.github/workflows/update.yml` runs daily: it looks up the latest release,
  rewrites the input with `scripts/update-ladybird.sh`, builds on x86_64 and
  aarch64, and pushes the bump to the default branch if both builds pass. If
  anything fails it opens an issue instead and the flake stays on the last
  working release.
- To update by hand: `./scripts/update-ladybird.sh [tag] && nix build -L .#ladybird`.

### Binary cache

Every build CI does (each release bump, and every push to `main` that changes
`flake.nix`, `flake.lock` or `package.nix`) is pushed to a
[Cachix](https://cachix.org) cache, so users download Ladybird instead of
compiling it. To set it up once:

1. Create a cache on cachix.org (free for public caches) and a write token for it.
2. In the repository: add the variable `CACHIX_NAME` (the cache name) and the
   secret `CACHIX_AUTH_TOKEN`.
3. Tell users to trust it, e.g. on NixOS:

   ```nix
   nix.settings = {
     substituters = [ "https://<name>.cachix.org" ];
     trusted-public-keys = [ "<name>.cachix.org-1:<key shown on cachix.org>" ];
   };
   ```

   or with `cachix use <name>`.

The cache only helps users whose nixpkgs matches this flake's lock, so consume
the package without `inputs.nixpkgs.follows`. The overlay builds against your own
nixpkgs and therefore usually compiles locally.

Without `CACHIX_NAME` set, CI still builds everything, it just doesn't cache it.

### Repository settings

The workflow pushes with `GITHUB_TOKEN`, so *Settings → Actions → General →
Workflow permissions* must allow read and write. If the default branch is
protected, allow GitHub Actions to push to it.

Note that nixpkgs itself is only moved when you run `nix flake update nixpkgs`.
