# VANTYX LINUX 47 (Solus Edition) - interactive shell welcome.
#
# Installed as /etc/profile.d/vantyx-welcome.sh: Solus's /etc/profile
# sources every /etc/profile.d/*.sh at login.  The guard makes it print
# ONLY for humans at an interactive terminal (never for cron, su -c,
# scripts or non-tty sessions) and never more than once per login shell.
#
# POSIX sh only; no external commands beyond uname and [ -t ] builtins,
# so it adds ~0ms to login.

if [ -n "${PS1:-}" ] && [ -t 1 ] && [ -t 2 ]; then
    case "${VANTYX_WELCOME_SHOWN:-}" in
        1) ;;
        *)
            VANTYX_WELCOME_SHOWN=1
            export VANTYX_WELCOME_SHOWN
            printf '\n'
            printf '  \033[38;2;185;190;200m__  \033[38;2;119;169;255m__     \033[0m\n'
            printf '  \033[38;2;185;190;200m\\ \\/ / \033[38;2;119;169;255m.__\033[0m \033[38;2;244;245;247mVANTYX LINUX 47\033[0m \033[38;2;185;190;200m(Solus Edition)\033[0m\n'
            printf '  \033[38;2;185;190;200m \\  / \033[38;2;119;169;255m|  |\033[0m  \033[38;2;185;190;200m%s - eopkg rolling\033[0m\n' "$(uname -m)"
            printf '  \033[38;2;185;190;200m /  \\ \033[38;2;119;169;255m|  |\033[0m  \033[38;2;185;190;200mtip: Super opens the menu, Ctrl+Alt+T the terminal\033[0m\n'
            printf '  \033[38;2;185;190;200m/_/\\_\\ \033[38;2;119;169;255m\\__|\033[0m\n'
            printf '\n'
            ;;
    esac
fi
