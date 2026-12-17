# BASH_ENV for OpenCode's non-interactive `bash -c` calls.
# MSYS2's /etc/profile is only read by login shells, so set up the toolchain
# PATH explicitly here. Kept POSIX-sh compatible and side-effect free.
if [ -z "${MSYSTEM:-}" ]; then
  MSYSTEM=UCRT64
fi

case "$MSYSTEM" in
  UCRT64)     msys2_prefix=/ucrt64 ;;
  MINGW64)    msys2_prefix=/mingw64 ;;
  MINGW32)    msys2_prefix=/mingw32 ;;
  CLANG64)    msys2_prefix=/clang64 ;;
  CLANG32)    msys2_prefix=/clang32 ;;
  CLANGARM64) msys2_prefix=/clangarm64 ;;
  *)          msys2_prefix= ;;
esac

case ":$PATH:" in
  *:/usr/bin:*)
    ;;
  *)
    PATH="${msys2_prefix:+$msys2_prefix/bin:}/usr/local/bin:/usr/bin:/bin${PATH:+:$PATH}"
    ;;
esac

export MSYSTEM PATH
unset msys2_prefix
