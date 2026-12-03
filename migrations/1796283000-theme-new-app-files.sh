# Theme templates for VS Code, Chromium-family browsers, Qt (qtengine), fcitx5, gum and RGB
# keyboards were added (docs/PARITY.md T1). Apply the current theme again so their files are
# written and the apps follow it now rather than at the next theme change.
theme=$(mercury-theme-current 2>/dev/null || true)
[[ -n $theme ]] || exit 0
mercury-theme-set "$theme" >/dev/null
