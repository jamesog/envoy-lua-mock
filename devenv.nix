{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

{
  env.LUA_PATH = "${config.env.DEVENV_ROOT}/?.lua;${config.env.DEVENV_ROOT}/?;;";
  packages = with pkgs; [
    git
    luaPackages.luaunit
    lua-language-server
  ];

  languages.lua.enable = true;

  enterTest = ''
    ./run_tests.sh
  '';
}
