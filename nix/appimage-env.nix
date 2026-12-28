# Run a program of our choice inside the FHS environment appimageTools uses.
# appimageTools.wrapAppImage is not an option: since Nixpkgs 26.11 it ignores
# runScript and always executes AppRun, which only real AppImages contain.
{ pkgs }:
{ pname, version, runScript, extraPkgs ? _: [ ], extraInstallCommands ? "" }:
let
  base = pkgs.appimageTools.defaultFhsEnvArgs;
in
pkgs.buildFHSEnv (base // {
  inherit pname version runScript extraInstallCommands;
  targetPkgs = p: base.targetPkgs p ++ extraPkgs p;
})
