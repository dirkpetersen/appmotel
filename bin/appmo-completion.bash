#!/usr/bin/env bash
# Bash completion script for appmo CLI
# Install: source /path/to/appmo-completion.bash
# Or copy to: /etc/bash_completion.d/appmo

_appmo_completions() {
  local cur prev opts
  COMPREPLY=()
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"

  # Main commands (rm/ls are hidden aliases for remove/list)
  local commands="add isolate remove rm list ls status start stop restart update check autopull logs top env exec backup restore backups backup-verify rollback unpin certs deploy-key self-update skill help"

  # App names: appmo keeps a readable list (the config dir is mode 700)
  local apps=""
  if [[ -r "/home/appmotel/.local/bin/.appmo-apps" ]]; then
    apps=$(tr '\n' ' ' < /home/appmotel/.local/bin/.appmo-apps)
  elif [[ -r "/home/appmotel/.config/appmotel" ]]; then
    apps=$(find /home/appmotel/.config/appmotel -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null)
  fi

  case "${COMP_CWORD}" in
    1)
      # First argument: complete commands
      COMPREPLY=($(compgen -W "${commands}" -- "${cur}"))
      ;;
    2)
      # Second argument: depends on command
      case "${prev}" in
        add)
          # No completion for add (needs app-name, github-url, branch)
          ;;
        isolate|remove|rm|status|start|stop|restart|update|check|logs|top|env|exec|backup|restore|backups|backup-verify|rollback|unpin)
          # Complete with app names
          COMPREPLY=($(compgen -W "${apps}" -- "${cur}"))
          ;;
        list|ls|self-update|certs|help)
          # No further arguments
          ;;
      esac
      ;;
    3)
      # Third argument: depends on command
      local cmd="${COMP_WORDS[1]}"
      case "${cmd}" in
        logs)
          COMPREPLY=($(compgen -W "--since --grep --follow" -- "${cur}"))
          ;;
        top)
          COMPREPLY=($(compgen -W "${apps}" -- "${cur}"))
          ;;
        restore|rollback|backup-verify)
          # Complete with backup IDs
          local app_name="${COMP_WORDS[2]}"
          local backups=""
          if [[ -d "/home/appmotel/.local/share/appmotel-backups/${app_name}" ]]; then
            backups=$(ls /home/appmotel/.local/share/appmotel-backups/${app_name} 2>/dev/null | tr '\n' ' ')
          fi
          COMPREPLY=($(compgen -W "${backups}" -- "${cur}"))
          ;;
        env)
          COMPREPLY=($(compgen -W "get set unset" -- "${cur}"))
          ;;
      esac
      ;;
  esac

  return 0
}

# Register for both the command and the appmotel alias so tab completion
# works regardless of which name is typed (completion is looked up by the
# literal first word, so the alias needs its own registration).
complete -F _appmo_completions appmo appmotel
