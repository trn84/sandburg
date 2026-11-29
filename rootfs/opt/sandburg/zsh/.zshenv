# Ubuntu's /etc/zsh/zshrc runs compinit itself unless this is set. oh-my-zsh
# runs it anyway (with its dump file in ~/.cache), so skip the second run and
# the .zcompdump it would write into this folder.
skip_global_compinit=1
