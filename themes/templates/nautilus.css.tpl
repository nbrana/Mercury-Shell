/* Mercury theme for Files (Nautilus), written by bin/mercury-theme-set. Do not edit: change
   the theme. ~/.config/gtk-4.0/gtk.css imports it (bin/mercury-theme-set-nautilus). Only
   Nautilus's windows take these colours; other GTK apps keep Adwaita. libadwaita draws
   every widget from these variables, and they reach the window's popovers and dialogs. */

window.nautilus-window {
  --accent-color: {{ accent }};
  --accent-bg-color: {{ accent }};
  --accent-fg-color: {{ background }};

  --destructive-color: {{ red }};
  --destructive-bg-color: {{ red }};
  --destructive-fg-color: {{ background }};
  --error-color: {{ red }};
  --error-bg-color: {{ red }};
  --error-fg-color: {{ background }};
  --success-color: {{ green }};
  --success-bg-color: {{ green }};
  --success-fg-color: {{ background }};
  --warning-color: {{ yellow }};
  --warning-bg-color: {{ yellow }};
  --warning-fg-color: {{ background }};

  --window-bg-color: {{ background }};
  --window-fg-color: {{ foreground }};
  --view-bg-color: {{ background }};
  --view-fg-color: {{ foreground }};

  --headerbar-bg-color: {{ background }};
  --headerbar-fg-color: {{ foreground }};
  --headerbar-backdrop-color: {{ background }};
  --headerbar-border-color: {{ foreground }};

  --sidebar-bg-color: {{ mix background foreground 5% }};
  --sidebar-fg-color: {{ foreground }};
  --sidebar-backdrop-color: {{ mix background foreground 3% }};
  --secondary-sidebar-bg-color: {{ mix background foreground 3% }};
  --secondary-sidebar-fg-color: {{ foreground }};
  --secondary-sidebar-backdrop-color: {{ mix background foreground 2% }};

  --card-bg-color: {{ mix background foreground 7% }};
  --card-fg-color: {{ foreground }};
  --thumbnail-bg-color: {{ mix background foreground 7% }};
  --thumbnail-fg-color: {{ foreground }};

  --dialog-bg-color: {{ mix background foreground 5% }};
  --dialog-fg-color: {{ foreground }};
  --popover-bg-color: {{ mix background foreground 6% }};
  --popover-fg-color: {{ foreground }};
}
