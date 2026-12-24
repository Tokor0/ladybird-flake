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
- When an update fails, `.github/workflows/autofix.yml` lets Claude Code try to
  repair the package, once per release. The result goes through the same builds
  and render test, and is proposed as a pull request; nothing is merged
  automatically. It needs the secret `CLAUDE_CODE_OAUTH_TOKEN` (from
  `claude setup-token`) or `ANTHROPIC_API_KEY`, and "Allow GitHub Actions to
  create and approve pull requests" under Settings > Actions > General. Without a
  secret it is skipped. If Claude rejects the login (tokens last one year), it
  says so on the issue and tries again once the secret is renewed. To retry
  otherwise, run the Autofix workflow by hand with the tag.
- When such a failure needed a person, `.github/workflows/improve.yml` lets
  Claude Code review it, once if Autofix breaks down and once when the issue is
  closed. It comments on the issue: either with a pull request for one change to
  `.github/autofix/` (Autofix's instructions, lessons and scripts) or `scripts/`,
  with a patch if a workflow file has to change, or with the reason why a person
  was needed anyway. To review an issue again, run the Improve workflow by hand.
- To update by hand: `./scripts/update-ladybird.sh [tag] && nix build -L .#ladybird`.

### Binary cache

Every build CI does (each release bump, and every push to `main` that changes
`flake.nix`, `flake.lock` or `package.nix`) is pushed to the Cachix cache
`tokoro.cachix.org`, so you can download Ladybird instead of compiling it.

- **`nix run` / `nix build` / `nix profile install` on this flake:** the flake's
  `nixConfig` offers the cache; answer yes when Nix asks (or pass
  `--accept-flake-config`). This only takes effect if your user is in
  `trusted-users`; otherwise use the NixOS settings below.
- **As an input of your own flake / NixOS config:** `nixConfig` of inputs is
  ignored, so add the cache yourself:

  ```nix
  nix.settings = {
    extra-substituters = [ "https://tokoro.cachix.org" ];
    extra-trusted-public-keys = [ "tokoro.cachix.org-1:ELJbO4Qp3QtnUmo2TcIKf3bhkF4vzy5OXl2vCOkUK2k=" ];
  };
  ```

  or run `cachix use tokoro`.

The cache only helps if your nixpkgs matches this flake's lock, so use the
package without `inputs.nixpkgs.follows`. The overlay builds against your own
nixpkgs and therefore usually compiles locally.

CI pushes using the repository variable `CACHIX_NAME` and the secret
`CACHIX_AUTH_TOKEN`; without them it still builds everything, just uncached.

### Repository settings

The workflow pushes with `GITHUB_TOKEN`, so *Settings → Actions → General →
Workflow permissions* must allow read and write. If the default branch is
protected, allow GitHub Actions to push to it.

Note that nixpkgs itself is only moved when you run `nix flake update nixpkgs`.
