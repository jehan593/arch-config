# ==============================================================================
# STANDARD ANSI COLORS — used by setup.sh/reset.sh, which run before the Nord
# theme is applied, so they use the terminal's own color slots instead of
# fixed Nord truecolor values.
# ==============================================================================
# BLUE carries the section headers, so it is bold: plain slot 34 is one of the
# darkest ANSI colors and disappears on dark palettes. Bold is the only way to
# reach a palette's brighter blue without the \e[9Xm codes this repo avoids.
export CYAN=$'\e[36m'
export BLUE=$'\e[1;34m'
export GREEN=$'\e[32m'
export YELLOW=$'\e[33m'
export RED=$'\e[31m'
