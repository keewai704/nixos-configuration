{
  cudaPkgs,
  inputs,
  lib,
}:
(cudaPkgs.callPackage "${inputs.llama-cpp}/.devops/nix/package.nix" {
  useCuda = true;
  llamaVersion = "0-unstable-${inputs.llama-cpp.lastModifiedDate}";
}).overrideAttrs
  (old: {
    cmakeFlags = old.cmakeFlags ++ [
      (lib.cmakeFeature "CMAKE_CUDA_ARCHITECTURES" "120a-real")
      (lib.cmakeBool "LLAMA_BUILD_TESTS" false)
      (lib.cmakeBool "GGML_AVX" true)
      (lib.cmakeBool "GGML_AVX2" true)
      (lib.cmakeBool "GGML_BMI2" true)
      (lib.cmakeBool "GGML_FMA" true)
      (lib.cmakeBool "GGML_F16C" true)
      (lib.cmakeBool "GGML_AVX512" true)
      (lib.cmakeBool "GGML_AVX512_VBMI" true)
      (lib.cmakeBool "GGML_AVX512_VNNI" true)
      (lib.cmakeBool "GGML_AVX512_BF16" true)
      (lib.cmakeBool "GGML_AVX_VNNI" true)
    ];
  })
