# zsh for the web terminal (start-terminal.sh sets ZDOTDIR to this folder).
# A trimmed copy of the maintainer's local setup: oh-my-zsh with Powerlevel10k.
# Everything machine-specific (PATH tweaks, wrappers, aliases for tools that
# are not in the image) is left out on purpose.

# Enable Powerlevel10k instant prompt. Should stay close to the top of .zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# oh-my-zsh is installed in the image from a pinned commit, so it must never
# try to update itself (and never ask about it).
export ZSH=/opt/ohmyzsh
zstyle ':omz:update' mode disabled
# Keep generated files out of this (shipped) folder.
ZSH_COMPDUMP="${XDG_CACHE_HOME:-$HOME/.cache}/zcompdump-${ZSH_VERSION}"

ZSH_THEME="powerlevel10k/powerlevel10k"

plugins=(
  docker
  git
  zsh-autosuggestions
)

source $ZSH/oh-my-zsh.sh

alias cc="clear"

# To customize prompt, run `p10k configure` or edit .p10k.zsh next to this file.
[[ ! -f ${ZDOTDIR:-$HOME}/.p10k.zsh ]] || source ${ZDOTDIR:-$HOME}/.p10k.zsh
