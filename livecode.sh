#!/bin/bash
# livecode - Universal Deployment Script
# Dependencies: jq, fzf

CONFIG_FILE="$HOME/.livecode_projects.json"

# ------------------ Helpers ------------------
check_dependencies() {
  for dep in jq fzf; do
    if ! command -v $dep &>/dev/null; then
      echo "⚠️ $dep not found. Installing..."
      if command -v apt-get &>/dev/null; then
        sudo apt-get install -y $dep
      elif command -v yum &>/dev/null; then
        sudo yum install -y $dep
      else
        echo "❌ Could not install $dep. Please install manually."
        exit 1
      fi
    fi
  done
}

init_config() {
  if [ ! -f "$CONFIG_FILE" ]; then
    echo "{}" >"$CONFIG_FILE"
  fi
}

print_help() {
  cat <<EOF
Usage: livecode [command]

Commands:
  add        Add a new project
  update     Update an existing project
  remove     Remove a project
  deploy     Deploy a project (default if no command given)
  list       List all configured projects
  --help     Show this help message

Examples:
  livecode add
  livecode update
  livecode remove
  livecode list
  livecode deploy
  livecode   # same as deploy
EOF
}

list_projects() {
  echo "📋 Configured Projects:"
  jq -r 'to_entries[] | "\(.key): path=\(.value.path), branch=\(.value.branch), pm2=\(.value.pm2), repo=\(.value.repo)"' "$CONFIG_FILE" \
    | column -t -s,
}

add_project() {
  echo "➕ Adding new project"
  read -p "Project Name (alias): " name
  read -p "Project Path: " path
  read -p "Default Branch (e.g. master/main/dev): " branch
  read -p "PM2 Process ID: " pm2id
  read -p "Build command (or leave blank if none): " buildcmd
  read -p "GitHub Repo URL (e.g. https://github.com/user/repo.git): " repo
  read -p "GitHub Username: " ghuser
  read -s -p "GitHub Token/Password: " ghtoken
  echo ""

  jq --arg n "$name" --arg p "$path" --arg b "$branch" --arg pm2 "$pm2id" \
     --arg bc "$buildcmd" --arg r "$repo" --arg u "$ghuser" --arg t "$ghtoken" \
    '.[$n] = {path:$p, branch:$b, pm2:$pm2, build:$bc, repo:$r, user:$u, token:$t}' \
    "$CONFIG_FILE" >"$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"

  echo "✅ Project '$name' added."
}

update_project() {
  echo "✏️ Updating project"
  name=$(jq -r 'keys[]' "$CONFIG_FILE" | fzf --prompt="Select project to update: ")
  if [ -z "$name" ]; then echo "❌ No project selected"; exit 1; fi

  project=$(jq -r --arg n "$name" '.[$n]' "$CONFIG_FILE")

  read -p "New Path (leave blank to keep current): " path
  read -p "New Branch (leave blank to keep current): " branch
  read -p "New PM2 ID (leave blank to keep current): " pm2id
  read -p "New Build Command (leave blank to keep current): " buildcmd
  read -p "New Repo URL (leave blank to keep current): " repo
  read -p "New GitHub Username (leave blank to keep current): " ghuser
  read -s -p "New GitHub Token/Password (leave blank to keep current): " ghtoken
  echo ""

  new_path=${path:-$(echo "$project" | jq -r '.path')}
  new_branch=${branch:-$(echo "$project" | jq -r '.branch')}
  new_pm2=${pm2id:-$(echo "$project" | jq -r '.pm2')}
  new_build=${buildcmd:-$(echo "$project" | jq -r '.build')}
  new_repo=${repo:-$(echo "$project" | jq -r '.repo')}
  new_user=${ghuser:-$(echo "$project" | jq -r '.user')}
  new_token=${ghtoken:-$(echo "$project" | jq -r '.token')}

  jq --arg n "$name" --arg p "$new_path" --arg b "$new_branch" --arg pm2 "$new_pm2" \
     --arg bc "$new_build" --arg r "$new_repo" --arg u "$new_user" --arg t "$new_token" \
    '.[$n] = {path:$p, branch:$b, pm2:$pm2, build:$bc, repo:$r, user:$u, token:$t}' \
    "$CONFIG_FILE" >"$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"

  echo "✅ Project '$name' updated."
}

remove_project() {
  echo "🗑️ Removing project"
  name=$(jq -r 'keys[]' "$CONFIG_FILE" | fzf --prompt="Select project to remove: ")
  if [ -z "$name" ]; then echo "❌ No project selected"; exit 1; fi

  read -p "Are you sure you want to delete project '$name'? (y/n): " confirm
  if [[ "$confirm" == "y" ]]; then
    jq "del(.\"$name\")" "$CONFIG_FILE" >"$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
    echo "✅ Project '$name' removed."
  else
    echo "❌ Cancelled."
  fi
}

deploy_project() {
  name=$(jq -r 'keys[]' "$CONFIG_FILE" | fzf --prompt="Select project: ")
  if [ -z "$name" ]; then echo "❌ No project selected"; exit 1; fi

  project=$(jq -r --arg n "$name" '.[$n]' "$CONFIG_FILE")
  path=$(echo "$project" | jq -r '.path')
  branch=$(echo "$project" | jq -r '.branch')
  pm2id=$(echo "$project" | jq -r '.pm2')
  buildcmd=$(echo "$project" | jq -r '.build')
  repo=$(echo "$project" | jq -r '.repo')
  ghuser=$(echo "$project" | jq -r '.user')
  ghtoken=$(echo "$project" | jq -r '.token')

  echo "🚀 Deploying project: $name"
  cd "$path" || { echo "❌ Path not found"; exit 1; }

  # Ask commit hash only
  read -p "Do you want to note down last commit hash? (y/n): " getcommit
  if [[ "$getcommit" == "y" ]]; then
    git log -1
    read -p "Press Enter once noted..."
  fi

  # Pull latest
  echo "📥 Pulling code from branch $branch..."
  sudo git pull origin "$branch"

# Build step if defined with fail-safe
if [ -n "$buildcmd" ]; then
  echo "🏗️ Running build..."
  
  # Save current commit hash
  LAST_COMMIT=$(git rev-parse HEAD)

  # Try building
  if sudo $buildcmd; then
    echo "✅ Build succeeded."
  else
    echo "❌ Build failed! Rolling back to last commit $LAST_COMMIT..."
    
    # Rollback to previous commit
    sudo git reset --hard $LAST_COMMIT

    echo "🔄 Retrying build..."
    if sudo $buildcmd; then
      echo "✅ Build succeeded after rollback."
    else
      echo "❌ Build still failed. Deployment aborted!"
      exit 1
    fi
  fi
fi


  # Restart & Reload PM2
  echo "♻️ Restarting & Reloading PM2 (ID: $pm2id)..."
  sudo pm2 reload "$pm2id"
  sudo pm2 restart "$pm2id"

  sudo pm2 status
  echo "✅ Deployment finished for $name"
}

# ------------------ Main ------------------
check_dependencies
init_config

case "$1" in
add) add_project ;;
update) update_project ;;
remove) remove_project ;;
list) list_projects ;;
--help|-h|help) print_help ;;
deploy | "") deploy_project ;;
*) echo "❌ Unknown command. Use --help to see available options." ;;
esac

