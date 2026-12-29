{
  lib,
  stdenv,
  cmake,
  curl,
  libcpr,
  nlohmann_json,
  openssl,
  plog,
  upstream,
}:
stdenv.mkDerivation {
  pname = "bondriver-linuxmirakurun";
  version = "0-unstable-${upstream.shortRev}";
  src = upstream;
  patches = [ ./receiver.patch ];
  postPatch = ''
    substituteInPlace CMakeLists.txt \
      --replace-fail $'\tjson\n' $'\tnlohmann_json\n' \
      --replace-fail 'FetchContent_MakeAvailable(json)' 'FetchContent_MakeAvailable(nlohmann_json)'
  '';
  nativeBuildInputs = [ cmake ];
  buildInputs = [
    curl
    libcpr
    nlohmann_json
    openssl
    plog
  ];
  cmakeFlags = [ "-DFETCHCONTENT_TRY_FIND_PACKAGE_MODE=ALWAYS" ];
  installPhase = ''
    runHook preInstall
    install -Dm755 BonDriver_LinuxMirakurun.so $out/lib/BonDriver_LinuxMirakurun.so
    runHook postInstall
  '';
  meta = {
    description = "Native Linux BonDriver for Mirakurun-compatible servers";
    homepage = "https://github.com/hendecarows/BonDriver_LinuxMirakurun";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
