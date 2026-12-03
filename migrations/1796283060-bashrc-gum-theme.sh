# dotfiles/bashrc now sources the theme's gum colours (~/.config/mercury/theme/gum.sh). A
# ~/.bashrc copied from dotfiles/ (not a link to it) gets the same lines, before the Mercury
# functions; a .bashrc of the user's own is left alone.
rc=$HOME/.bashrc
[[ -f $rc && ! -L $rc ]] || exit 0
grep -q 'mercury/bash/functions.sh' "$rc" || exit 0
grep -q 'mercury/theme/gum.sh' "$rc" && exit 0
cp -- "$rc" "$rc.mercury-bak-$(date +%Y%m%d-%H%M%S)"
tmp=$(mktemp)
awk '
  !done && /mercury\/bash\/functions\.sh/ && /^if / {
    print "if [[ -r ${XDG_CONFIG_HOME:-$HOME/.config}/mercury/theme/gum.sh ]]; then"
    print "  source \"${XDG_CONFIG_HOME:-$HOME/.config}/mercury/theme/gum.sh\""
    print "fi"
    print ""
    done = 1
  }
  { print }
' "$rc" >"$tmp"
cat -- "$tmp" >"$rc"
rm -f -- "$tmp"
