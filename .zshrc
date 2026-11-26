export SHELL_SESSION_HISTORY=0
HISTFILE="$HOME/.zsh_history"
HISTSIZE=1333337
SAVEHIST=1333337
setopt EXTENDED_HISTORY        # timestamp + duration per entry
setopt INC_APPEND_HISTORY_TIME # write each command as it finishes
setopt SHARE_HISTORY           # other open terminals see it immediately
unsetopt HIST_IGNORE_SPACE HIST_IGNORE_DUPS HIST_IGNORE_ALL_DUPS HIST_SAVE_NO_DUPS

