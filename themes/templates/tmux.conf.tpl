# Written by bin/mercury-theme-set from the theme's colors. Do not edit: change the theme.
# Source it from ~/.config/tmux/tmux.conf with: source-file ~/.config/mercury/theme/tmux.conf

set -g status-style "bg={{ background }},fg={{ muted }}"
set -g status-left-style "fg={{ accent }},bold"
set -g window-status-style "fg={{ muted }}"
set -g window-status-current-style "fg={{ accent }},bold"
set -g pane-border-style "fg={{ selection }}"
set -g pane-active-border-style "fg={{ accent }}"
set -g message-style "bg={{ surface }},fg={{ foreground }}"
set -g message-command-style "bg={{ surface }},fg={{ accent }}"
set -g mode-style "bg={{ selection }},fg={{ foreground }}"
set -g cursor-colour "{{ bright_foreground }}"
