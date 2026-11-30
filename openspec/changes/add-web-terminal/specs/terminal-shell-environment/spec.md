## ADDED Requirements

### Requirement: zsh with oh-my-zsh and Powerlevel10k
A terminal session SHALL run zsh with oh-my-zsh and the Powerlevel10k theme, using the same prompt layout and settings as the maintainer's local setup (Powerlevel10k "rainbow" style, two lines, Nerd Font icons).

#### Scenario: Session start
- **WHEN** a user opens the terminal and authenticates
- **THEN** the shell is zsh and the Powerlevel10k prompt is shown

#### Scenario: Theme settings
- **WHEN** a user inspects `$ZSH_THEME` and `$POWERLEVEL9K_MODE`
- **THEN** they are `powerlevel10k/powerlevel10k` and `nerdfont-complete`

### Requirement: Opens straight to a prompt
A session SHALL open directly at a usable prompt: no Powerlevel10k configuration wizard, no oh-my-zsh update prompt, and no dependence on internet access at session start.

#### Scenario: First session on a fresh pod
- **WHEN** the first session opens on a pod that has no internet access
- **THEN** the prompt appears without a wizard, update question or error message

#### Scenario: Git status segment
- **WHEN** the user changes into a git repository
- **THEN** the prompt shows its branch and status without downloading anything

### Requirement: Plugins
The shell SHALL load the oh-my-zsh plugins `git`, `docker` and `zsh-autosuggestions`. Plugins for tools that are not in the image (kubectl, oc, gcloud, skaffold, terraform) SHALL NOT be loaded.

#### Scenario: Autosuggestions
- **WHEN** the user types the beginning of a command that is in the history
- **THEN** the rest is suggested inline

#### Scenario: Git aliases
- **WHEN** the user runs `alias gst`
- **THEN** it is defined as `git status`

### Requirement: Start directory
A new session SHALL start in `/workspace/projects`, the folder the file server and the services work in.

#### Scenario: New session
- **WHEN** a session opens
- **THEN** `pwd` prints `/workspace/projects`

### Requirement: Encoding and colors
A session SHALL use a UTF-8 locale and report `xterm-256color` as the terminal type, so powerline symbols and the Powerlevel10k colors render.

#### Scenario: Terminal settings
- **WHEN** a user runs `echo $TERM` and `locale charmap`
- **THEN** the output is `xterm-256color` and `UTF-8`

### Requirement: Nerd Font in the browser
The terminal page SHALL ask the browser for the font family `MesloLGS NF` and fall back to a generic monospace font when it is not installed.

#### Scenario: Font installed on the viewer's machine
- **WHEN** the viewer has MesloLGS NF installed
- **THEN** prompt icons and separators render as in the maintainer's local terminal

#### Scenario: Font missing
- **WHEN** the viewer does not have the font
- **THEN** the terminal still works, with placeholder glyphs where icons would be

### Requirement: Shell configuration is free of local specifics
The shell configuration shipped in the image SHALL NOT contain the maintainer's user name, home or tool paths, host names, credentials, or aliases and functions for tools that are not in the image.

#### Scenario: Shipped files
- **WHEN** the non-comment lines of the shipped `.zshrc` and `.p10k.zsh` are searched for `/Users/`, the maintainer's user name and local tools (`herdr`, `claude`, bun, rustup, lmstudio), the files for alias or function definitions of tools not in the image, and for key, token or password assignments
- **THEN** there are no matches

#### Scenario: Upstream template text stays
- **WHEN** `.p10k.zsh` mentions a tool in Powerlevel10k's own template settings or comments (for example the kubecontext segment's command list)
- **THEN** this is not a local specific, and the file stays an unchanged copy
