# Ladybird built from a tagged upstream release.
#
# Derived from nixpkgs' pkgs/by-name/la/ladybird/package.nix, adapted to the
# alpha releases. Everything that upstream pins inside its own tree (Rust
# crates, pdf.js, LLVM libc headers, FFmpeg headers) is read from that tree at
# evaluation time, together with upstream's hashes, so bumping `src` is the
# only thing an update has to do.
{
  lib,
  stdenv,
  src,
  version,
  fetchurl,
  fetchFromGitHub,
  runCommand,
  unzip,
  chromium-hsts-preload-list,
  cmake,
  gitMinimal,
  ninja,
  pkg-config,
  curlFull, # WebSocket support
  libavif,
  angle, # libEGL
  brotli,
  cpptrace,
  glib,
  glslang,
  harfbuzz,
  libdrm,
  libgbm,
  libGL,
  libjpeg_turbo,
  libpng,
  libpsl,
  libxml2,
  libedit,
  libpulseaudio,
  libwebp,
  mimalloc,
  openssl,
  perl,
  libxscrnsaver, # idle time on X11
  pipewire, # CameraServer, ScreenCaptureServer
  python3,
  qt6Packages,
  woff2,
  wuffs,
  cargo,
  fast-float,
  ffmpeg,
  fontconfig,
  rustPlatform,
  rustc,
  simdutf,
  skia,
  libtommath,
  libva,
  libyuv,
  sdl3,
  icu78,
  simdjson,
  sqlite,
  vulkan-headers,
  vulkan-loader,
  vulkan-memory-allocator,
  zlib,
  zmij,
}:

let
  vcpkgJson = lib.importJSON "${src}/vcpkg.json";

  # Version of a dependency as pinned in upstream's vcpkg.json overrides.
  vcpkgVersion =
    name:
    let
      matches = lib.filter (o: o.name == name) vcpkgJson.overrides;
    in
    assert lib.assertMsg (matches != [ ]) "ladybird: '${name}' is not pinned in vcpkg.json";
    lib.head (lib.splitString "#" (lib.head matches).version);

  # SHA-512 that upstream's vcpkg overlay port expects for its download.
  overlayPortSha512 =
    port:
    let
      portfile = builtins.readFile "${src}/Meta/CMake/vcpkg/overlay-ports/${port}/portfile.cmake";
      m = builtins.match ".*SHA512[[:space:]]+([0-9a-f]{128}).*" portfile;
    in
    assert lib.assertMsg (m != null) "ladybird: no SHA512 in the ${port} overlay port";
    lib.head m;

  # pdf.js, patched like upstream's vcpkg port does it.
  pdfjsVersion = vcpkgVersion "pdfjs";
  pdfjs =
    runCommand "pdfjs-ladybird-${pdfjsVersion}"
      {
        src = fetchurl {
          url = "https://github.com/mozilla/pdf.js/releases/download/v${pdfjsVersion}/pdfjs-${pdfjsVersion}-dist.zip";
          sha512 = overlayPortSha512 "pdfjs";
        };
        nativeBuildInputs = [ unzip ];
      }
      ''
        mkdir dist && cd dist
        unzip -q $src
        patch -p1 < ${src}/Meta/CMake/vcpkg/overlay-ports/pdfjs/0001-ladybird-embed.patch
        d=$out/share/pdfjs
        mkdir -p $d/build $d/web/locale
        cp build/*.mjs $d/build/
        cp web/viewer.html web/viewer.mjs web/viewer.css $d/web/
        cp -r web/images web/wasm $d/web/
        cp -r web/locale/en-US $d/web/locale/
        echo '{"en-us":"en-US/viewer.ftl"}' > $d/web/locale/locale.json
      '';

  # Header-only math functions from LLVM libc, at the commit upstream pins.
  llvmLibcRev = vcpkgVersion "llvm-libc";
  llvm-libc =
    runCommand "llvm-libc-headers-${lib.substring 0 12 llvmLibcRev}"
      {
        src = fetchurl {
          url = "https://github.com/llvm/llvm-project/archive/${llvmLibcRev}.tar.gz";
          sha512 = overlayPortSha512 "llvm-libc";
        };
      }
      ''
        tar xzf $src "llvm-project-${llvmLibcRev}/libc"
        cd llvm-project-${llvmLibcRev}/libc
        for dir in hdr include shared src/__support src/string/memory_utils; do
          find $dir -name '*.h' -exec install -Dm644 {} $out/include/llvm-libc/{} \;
        done
      '';

  # Ladybird's Vulkan video decoder also compiles against the headers of the
  # FFmpeg major versions it is not built against. Upstream lists the release
  # archives with their SHA-256 in system_ffmpeg_headers.cmake, which also has
  # the download URL and the name in the cache, as templates for a version.
  ffmpegHeaderArchives =
    let
      cmakeFile = builtins.readFile "${src}/Meta/CMake/system_ffmpeg_headers.cmake";
      entries = lib.filter lib.isList (
        builtins.split "\"([0-9]+)\\|([0-9.]+)\\|([0-9a-f]{64})\"" cmakeFile
      );
      ffmpegMajor = lib.versions.major ffmpeg.version;
      template =
        what: regex: version:
        let
          m = builtins.match ".*${regex}.*" cmakeFile;
        in
        assert lib.assertMsg (m != null) "ladybird: no ${what} in system_ffmpeg_headers.cmake";
        lib.replaceStrings [ "\${version}" ] [ version ] (lib.head m);
      archiveUrl = template "download URL" "download_file\\(\"([^\"]+)\"";
      archiveName = template "archive name" "[{]SYSTEM_FFMPEG_HEADERS_CACHE_PATH[}]/([^\"/]+)\"";
    in
    map (e: rec {
      name = archiveName (lib.elemAt e 1);
      archive = fetchurl {
        inherit name;
        url = archiveUrl (lib.elemAt e 1);
        sha256 = lib.elemAt e 2;
      };
    }) (lib.filter (e: lib.versions.major (lib.elemAt e 1) != ffmpegMajor) entries);

  # Upstream's Flatpak is also built offline and against upstream libraries, so
  # its manifest lists the files that the build otherwise downloads, and the
  # patches that Ladybird needs in its dependencies.
  flatpakSources =
    let
      manifest = lib.importJSON "${src}/Meta/CMake/flatpak/org.ladybird.Ladybird.json";
    in
    module:
    lib.concatMap (m: lib.filter lib.isAttrs (m.sources or [ ])) (
      lib.filter (m: lib.isAttrs m && m.name == module) manifest.modules
    );

  # Files for the download cache. Two are handled separately: the HSTS preload
  # list comes from nixpkgs, and which FFmpeg headers are needed depends on the
  # FFmpeg in nixpkgs.
  cachedDownloads =
    map
      (s: {
        dir = lib.removeSuffix "/" s.dest;
        name = s.dest-filename or (baseNameOf s.url);
        file = fetchurl { inherit (s) url sha256; };
      })
      (
        lib.filter (
          s:
          s.type == "file"
          && lib.hasPrefix "Caches/" (s.dest or "")
          && !lib.hasPrefix "Caches/HSTSPreload" s.dest
          && !lib.hasPrefix "Caches/FFmpegHeaders" s.dest
        ) (flatpakSources "Ladybird")
      );

  # Copied out of the source tree, so that mimalloc only rebuilds when a patch
  # changes, not with every release.
  mimallocPatches = map (
    s:
    builtins.toFile "mimalloc-${baseNameOf s.path}" (
      builtins.readFile "${src}/Meta/CMake/flatpak/${s.path}"
    )
  ) (lib.filter (s: s.type == "patch") (flatpakSources "mimalloc"));
in
stdenv.mkDerivation (finalAttrs: {
  pname = "ladybird";
  inherit version src;

  # Cargo.lock has no git dependencies, so no hashes are needed here.
  cargoDeps = rustPlatform.importCargoLock {
    lockFile = "${src}/Cargo.lock";
  };

  postPatch = ''
    # New Rust releases can deprecate APIs that a release still uses.
    substituteInPlace Meta/CMake/rust_crate.cmake \
      --replace-fail 'set(RUSTC_TARGET_FLAGS -Dwarnings ' 'set(RUSTC_TARGET_FLAGS '

    # Upstream suffixes its reduced FFmpeg build to coexist with system FFmpeg.
    # Use nixpkgs' FFmpeg, which already provides the additional decoders.
    substituteInPlace Meta/CMake/check_for_dependencies.cmake \
      --replace-fail libavcodec-ladybird libavcodec \
      --replace-fail libavutil-ladybird libavutil \
      --replace-fail libswresample-ladybird libswresample

    # LibMediaCodecs dlopen()s FFmpeg by soname and relies on an RPATH entry for
    # it, which the fixup phase strips because nothing links it. Use the full path.
    substituteInPlace Libraries/LibMediaCodecs/CMakeLists.txt \
      --replace-fail '="''${LADYBIRD_BUNDLED_AVCODEC_SONAME}"' '="${lib.getLib ffmpeg}/lib/''${LADYBIRD_BUNDLED_AVCODEC_SONAME}"' \
      --replace-fail '="''${LADYBIRD_BUNDLED_LIBSWRESAMPLE_SONAME}"' '="${lib.getLib ffmpeg}/lib/''${LADYBIRD_BUNDLED_LIBSWRESAMPLE_SONAME}"'

    # Same for libgbm, used for GPU buffer sharing.
    substituteInPlace Libraries/LibGfx/GBMAllocation.cpp \
      --replace-fail 'dlopen("libgbm.so.1"' 'dlopen("${lib.getLib libgbm}/lib/libgbm.so.1"'

    # Same for libva, used for VA-API video decoding (only its headers are built
    # against). Releases before 2026.49.0 have no VA-API support.
    if [ -e Libraries/LibMediaCodecs/VAAPI/VAAPIDisplay.cpp ]; then
      substituteInPlace Libraries/LibMediaCodecs/VAAPI/VAAPIDisplay.cpp \
        --replace-fail 'dlopen("libva-drm.so.2"' 'dlopen("${lib.getLib libva}/lib/libva-drm.so.2"' \
        --replace-fail 'dlopen("libva.so.2"' 'dlopen("${lib.getLib libva}/lib/libva.so.2"'
    fi

    # Same for PipeWire, used for screen capture. Releases before 2026.53.1 have
    # no ScreenCaptureServer.
    if [ -e Services/ScreenCaptureServer/Rust/src/pipewire/library.rs ]; then
      substituteInPlace Services/ScreenCaptureServer/Rust/src/pipewire/library.rs \
        --replace-fail 'c"libpipewire-0.3.so.0"' 'c"${lib.getLib pipewire}/lib/libpipewire-0.3.so.0"'
    fi

    # Cargo runs a script from here as its rustc. Releases before 2026.53.1 do
    # not have it.
    if [ -e Meta/CargoReplay ]; then
      patchShebangs Meta/CargoReplay
    fi

    # Accept whichever ICU 78.x nixpkgs ships.
    perl -0pi -e \
      's/find_package\(ICU 78\.[0-9]+ EXACT REQUIRED COMPONENTS data i18n uc\)/find_package(ICU ${icu78.version} EXACT REQUIRED COMPONENTS data i18n uc)/ or die "ICU dependency not found\n"' \
      Meta/CMake/check_for_dependencies.cmake

    # The cmake hook passes absolute install dirs; keep build dirs and RPATH relative.
    substituteInPlace Meta/CMake/lagom_install_options.cmake \
      --replace-fail "\''${CMAKE_INSTALL_BINDIR}" "bin" \
      --replace-fail "\''${CMAKE_INSTALL_LIBDIR}" "lib"
  '';

  preConfigure = ''
    # Pre-seed the download cache, since the build has no network access.
    mkdir -p build/Caches/HSTSPreload build/Caches/FFmpegHeaders
    cmakeFlagsArray+=("-DLADYBIRD_CACHE_DIR=$PWD/build/Caches")
    cp ${chromium-hsts-preload-list}/share/chromium-hsts-preload-list/transport_security_state_static.json \
      build/Caches/HSTSPreload/
  ''
  + lib.concatMapStrings (h: ''
    ln -s ${h.archive} build/Caches/FFmpegHeaders/${h.name}
  '') ffmpegHeaderArchives
  + lib.concatMapStrings (dir: ''
    mkdir -p build/${dir}
  '') (lib.unique (map (d: d.dir) cachedDownloads))
  + lib.concatMapStrings (d: ''
    ln -s ${d.file} build/${d.dir}/${d.name}
  '') cachedDownloads;

  nativeBuildInputs = [
    cargo
    cmake
    gitMinimal
    ninja
    perl
    pkg-config
    python3
    rustPlatform.cargoSetupHook
    rustc
    qt6Packages.wrapQtAppsHook
    glslang
  ];

  buildInputs = [
    curlFull
    brotli
    cpptrace
    fast-float
    ffmpeg
    fontconfig
    harfbuzz
    libavif
    angle # libEGL
    libGL
    libjpeg_turbo
    libpng
    libpsl
    libtommath
    libva
    libyuv
    libxml2
    libedit
    libwebp
    llvm-libc
    openssl
    libxscrnsaver # idle time on X11
    pipewire # CameraServer, ScreenCaptureServer
    qt6Packages.qtbase
    qt6Packages.qtpositioning
    qt6Packages.qtwayland
    sdl3
    simdutf
    (skia.overrideAttrs (prev: {
      # Ladybird also uses Skia's color management API directly.
      gnFlags = prev.gnFlags ++ [ "extra_cflags+=[\"-DSKCMS_DLL\"]" ];
    }))
    wuffs
    woff2
    icu78
    simdjson
    sqlite
    zlib
    zmij
    libpulseaudio.dev
    glib
    libdrm
    vulkan-headers
    vulkan-loader
    vulkan-memory-allocator
  ]
  # Releases since 2026.53.1 have their own allocator instead.
  ++ lib.optionals (lib.any (o: o.name == "mimalloc") vcpkgJson.overrides) [
    (mimalloc.overrideAttrs (prev: {
      # Ladybird uses heap APIs removed in mimalloc 3.
      version = "2.2.7";
      src = fetchFromGitHub {
        owner = "microsoft";
        repo = "mimalloc";
        tag = "v2.2.7";
        hash = "sha256-z9qMOTcGkURblZChXDGfQ58hrql52lG6EE1NQmxxuj0=";
      };
      patches = (prev.patches or [ ]) ++ mimallocPatches;
    }))
  ];

  cmakeFlags = [
    (lib.cmakeBool "LADYBIRD_ENABLE_LTO" false)
    (lib.cmakeBool "ENABLE_NETWORK_DOWNLOADS" false)
    (lib.cmakeBool "BUILD_TESTING" false)
    # Upstream defaults to -Ctarget-cpu=native for Rust, which cc-wrapper
    # cannot strip; target a portable baseline instead.
    (lib.cmakeBool "LADYBIRD_BASELINE_CPU_TARGET" true)
    # Without this the default ICU of other dependencies gets picked up.
    (lib.cmakeFeature "ICU_ROOT" (toString icu78.dev))
    (lib.cmakeFeature "PDFJS_DIR" "${pdfjs}/share/pdfjs")
    (lib.cmakeFeature "CMAKE_INSTALL_LIBEXECDIR" "libexec")
  ];

  # Newer releases name the browser executable `ladybird` instead of
  # `Ladybird`. Provide both names whichever one this release installs.
  postInstall = ''
    if [ -e $out/bin/ladybird ] && [ ! -e $out/bin/Ladybird ]; then
      ln -s ladybird $out/bin/Ladybird
    elif [ -e $out/bin/Ladybird ] && [ ! -e $out/bin/ladybird ]; then
      ln -s Ladybird $out/bin/ladybird
    fi
  '';

  # ld: [...]/OESVertexArrayObject.cpp.o: undefined reference to symbol 'glIsVertexArrayOES'
  # https://github.com/LadybirdBrowser/ladybird/issues/371#issuecomment-2616415434
  env.NIX_LDFLAGS = "-lGL -lfontconfig";

  passthru = {
    inherit pdfjs llvm-libc;
  };

  meta = {
    description = "Truly independent web browser (alpha release)";
    homepage = "https://ladybird.org";
    changelog = "https://github.com/LadybirdBrowser/ladybird/releases/tag/${version}";
    license = lib.licenses.bsd2;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "ladybird";
  };
})
