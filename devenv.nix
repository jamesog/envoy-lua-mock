{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

{
  packages = with pkgs; [
    git
    luaPackages.luaunit
    lua-language-server
  ];

  languages.lua.enable = true;
}
