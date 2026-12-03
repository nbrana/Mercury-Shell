# Mercury Shell: put ~/.local/bin on PATH for login shells. Installed to
# /etc/profile.d/mercury.sh by install.sh.
#
# mercury-install links the mercury-* commands into ~/.local/bin, and niri's binds, the
# shell's menu and its widgets run them by name. niri-session starts niri from a login shell
# and copies that shell's environment into the systemd user manager
# (systemctl --user import-environment), which replaces the PATH that
# ~/.config/environment.d set. /etc/profile reads this file in that login shell (bash, and
# zsh through /etc/zsh/zprofile), so the session gets the right PATH from the start.
case ":${PATH}:" in
  *":${HOME:-/nonexistent}/.local/bin:"*) ;;
  *) [ -n "${HOME:-}" ] && PATH="${HOME}/.local/bin:${PATH}" ;;
esac
export PATH

# Qt apps take the Mercury theme's colours through qtengine (AUR, Install > Style > Qt
# Theme), as in Omarchy; mercury-theme-set writes its colour scheme. Only when the plugin
# is installed and nothing else was chosen, so Qt never looks for a theme that is missing.
if [ -z "${QT_QPA_PLATFORMTHEME:-}" ]; then
  for _mercury_qt in /usr/lib/qt6/plugins/platformthemes/libqtengine*.so; do
    [ -e "$_mercury_qt" ] && export QT_QPA_PLATFORMTHEME=qtengine
    break
  done
  unset _mercury_qt
fi
