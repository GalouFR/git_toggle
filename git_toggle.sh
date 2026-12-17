#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# git_toggle: moves .git folders to a safe place and back (toggle), using "routes".
#
#   gitog                               main menu: LIST / ADD / DELETE / MAN / QUIT
#   gitog list                          list of routes to toggle (CANCEL, ALL, then each route)
#   gitog all                           toggle every .git
#   gitog <alias>                       toggle the .git of that route
#   gitog man                           show the routes, their project and where their .git is
#   gitog add [alias] [source] [dest]
#                                       add a route; whatever is not given is asked
#                                       (alias, then .git location, then destination)
#   gitog delete [alias]                delete a route (the .git is NOT moved)
#                                       (remove and rm work too)
#
# Menus: Up/Down arrows (or k/j) + Enter, or type the number of the entry.
# In sub-menus, CANCEL (or Backspace / Esc / q / Ctrl+D) goes back to the previous menu;
# in the main menu, QUIT (or Esc / q / Ctrl+D) quits.
# The menus use the alternate screen: nothing is left in the terminal history,
# only the final result (moves, route added/deleted) is printed.
# In the ADD questions, Ctrl+D or typing "cancel" goes back to the main menu.
#
# Linux only (needs bash 4+ and GNU coreutils: mv -T, realpath).
#
# Files (in ${XDG_CONFIG_HOME:-~/.config}/git_toggle/):
#   routes.tsv      one line per route: alias <TAB> project folder <TAB> path of the .git in the backup
#   default_backup  (optional) one line: default destination folder proposed by ADD
# The default destination can also be set with the GIT_TOGGLE_BACKUP environment variable.
# Without either, it is ~/git_toggle_backup.
set -euo pipefail

(( BASH_VERSINFO[0] >= 4 )) || { echo "ERROR: git_toggle needs bash 4 or newer." >&2; exit 1; }

CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/git_toggle"
CONF="$CONF_DIR/routes.tsv"
SETTINGS="$CONF_DIR/default_backup"
if   [[ -n ${GIT_TOGGLE_BACKUP:-} ]]; then DEFAULT_BACKUP=$GIT_TOGGLE_BACKUP
elif [[ -s $SETTINGS ]];              then DEFAULT_BACKUP=$(head -n 1 -- "$SETTINGS")
else                                       DEFAULT_BACKUP="$HOME/git_toggle_backup"
fi
RESERVED=" all list man help add delete remove rm cancel quit "

ALIAS=(); SRC=(); BAK=()
CANCELLED=0   # set to 1 by a sub-menu when the user picks CANCEL

# Interactive screen: the menus run in the terminal's "alternate screen" (like less or vim),
# so they leave no trace in the terminal history. Only the final result is printed
# in the normal terminal.
ALT=0
screen_enter() { if [[ -t 0 && -t 1 ]]; then printf '\e[?1049h'; ALT=1; fi; }
screen_leave() { if (( ALT == 1 )); then printf '\e[?25h\e[?1049l'; ALT=0; fi; }
screen_clear() { if (( ALT == 1 )); then printf '\e[H\e[2J'; echo "git_toggle"; echo; fi; }
pause()        { if (( ALT == 1 )); then echo; read -rsn1 -p "Press any key to go back..." || true; fi; }

trap 'screen_leave; [[ -t 1 ]] && printf "\e[?25h"' EXIT   # always restore the terminal
trap 'exit 130' INT

die() { screen_leave; echo "ERROR: $*" >&2; exit 1; }   # errors always end up in the normal terminal

# A sub-menu was cancelled: back to the previous menu (message only outside the interactive screen)
cancel_back() { (( ALT == 1 )) || echo "Cancelled."; CANCELLED=1; }

# ask <var> <prompt>: reads an answer (with path completion).
# Returns 1 if the user cancels (Ctrl+D or "cancel").
ask() {
  local __answer
  if ! read -rep "$2" __answer; then echo; return 1; fi
  [[ ${__answer,,} == cancel ]] && return 1
  printf -v "$1" '%s' "$__answer"
}

# --- Menu selector ------------------------------------------------------------

# menu_select <first_number> <hint> <item>...
# Shows the items numbered from <first_number>. In a terminal:
#   Up/Down (or k/j) move, Enter selects, a number selects directly,
#   Backspace / Esc / q / Ctrl+D cancel (MENU_KEY tells which: back | cancel).
# Without a terminal (pipe), falls back to typing a number ("cancel" or EOF cancel).
# Sets SEL to the chosen position (0-based). Returns 1 if cancelled.
SEL=-1
MENU_KEY=""
menu_select() {
  local first=$1 hint=$2; shift 2
  local items=("$@")
  local n=${#items[@]} last cur=0 key rest typed="" num i
  last=$(( first + n - 1 ))
  SEL=-1; MENU_KEY=""

  if [[ ! -t 0 || ! -t 1 ]]; then
    for i in "${!items[@]}"; do printf '  %d) %s\n' $((first + i)) "${items[$i]}"; done
    while true; do
      read -rp "Choice: " key || { echo; MENU_KEY=cancel; return 1; }
      [[ ${key,,} == cancel ]] && { MENU_KEY=cancel; return 1; }
      if [[ $key =~ ^[0-9]+$ ]] && (( 10#$key >= first && 10#$key <= last )); then
        SEL=$(( 10#$key - first )); return 0
      fi
      echo "Invalid choice."
    done
  fi

  local cols; cols=$(tput cols 2>/dev/null || echo 80)
  draw() {
    local j line
    for j in "${!items[@]}"; do
      line=$(printf '%d) %s' $((first + j)) "${items[$j]}")
      (( ${#line} > cols - 4 )) && line="${line:0:cols-7}..."
      if (( j == cur )); then printf '\r\e[2K\e[7m> %s\e[0m\n' "$line"
      else                    printf '\r\e[2K  %s\n' "$line"
      fi
    done
    printf '\r\e[2K\e[2m(Up/Down + Enter, or a number. %s)\e[0m' "$hint"
  }
  printf '\e[?25l'                       # hide the cursor while navigating
  draw
  while true; do
    if ! IFS= read -rsn1 key; then key=$'\x04'; fi
    case $key in
      $'\e')
        rest=""; IFS= read -rsn2 -t 0.05 rest || true
        case $rest in
          '[A'|'OA') typed=""; cur=$(( (cur - 1 + n) % n )) ;;
          '[B'|'OB') typed=""; cur=$(( (cur + 1) % n )) ;;
          '')        SEL=-1; MENU_KEY=cancel; break ;;
          *)         typed="" ;;
        esac ;;
      k) typed=""; cur=$(( (cur - 1 + n) % n )) ;;
      j) typed=""; cur=$(( (cur + 1) % n )) ;;
      ''|$'\n'|$'\r') SEL=$cur; break ;;
      q|Q|$'\x04') SEL=-1; MENU_KEY=cancel; break ;;
      $'\x7f'|$'\b') SEL=-1; MENU_KEY=back; break ;;
      [0-9])
        typed+=$key; num=$(( 10#$typed ))
        if (( num >= first && num <= last )); then
          cur=$(( num - first ))
          # no longer number starts with these digits: select right away
          if (( num * 10 > last )); then SEL=$cur; break; fi
        else
          typed=$key; num=$(( 10#$typed ))
          if (( num >= first && num <= last )); then
            cur=$(( num - first ))
            if (( num * 10 > last )); then SEL=$cur; break; fi
          else
            typed=""
          fi
        fi ;;
      *) typed="" ;;
    esac
    printf '\e[%dA' "$n"                 # back to the first item line, then redraw
    draw
  done
  printf '\r\e[2K\e[?25h'                # clear the hint line, show the cursor again
  (( SEL >= 0 ))
}

# --- Routes file --------------------------------------------------------------

init_conf() {
  [[ -f $CONF ]] && return 0
  mkdir -p "$CONF_DIR"
  printf '# alias\tproject folder\tpath of the .git in the backup\n' > "$CONF"   # no route yet
}

load_routes() {
  ALIAS=(); SRC=(); BAK=()
  local a s b
  while IFS=$'\t' read -r a s b; do
    [[ -z $a || $a == \#* ]] && continue
    ALIAS+=("$a"); SRC+=("$s"); BAK+=("$b")
  done < "$CONF"
}

save_routes() {
  local tmp i
  tmp=$(mktemp "$CONF_DIR/.routes.XXXXXX")
  printf '# alias\tproject folder\tpath of the .git in the backup\n' > "$tmp"
  for i in "${!ALIAS[@]}"; do
    printf '%s\t%s\t%s\n' "${ALIAS[$i]}" "${SRC[$i]}" "${BAK[$i]}" >> "$tmp"
  done
  mv -f -- "$tmp" "$CONF"
}

index_of() {
  local i
  for i in "${!ALIAS[@]}"; do
    [[ ${ALIAS[$i]} == "$1" ]] && { echo "$i"; return 0; }
  done
  return 1
}

# --- State --------------------------------------------------------------------

# Prints: home | backup | both | none
state() {
  local src="${SRC[$1]}/.git" dst="${BAK[$1]}"
  if   [[ -e $src && -e $dst ]]; then echo both
  elif [[ -e $src ]];             then echo home
  elif [[ -e $dst ]];             then echo backup
  else                                 echo none
  fi
}

label() {
  case $1 in
    home)   echo "in project" ;;
    backup) echo "SAFE (in backup)" ;;
    both)   echo "CONFLICT: in project AND in backup" ;;
    none)   echo "NOT FOUND" ;;
  esac
}

show_man() {
  echo "Routes (file: $CONF)"
  echo
  if (( ${#ALIAS[@]} == 0 )); then
    echo "  (no route)"
    echo
  fi
  local i
  for i in "${!ALIAS[@]}"; do
    printf '  %s\n' "${ALIAS[$i]}"
    printf '      state   : %s\n' "$(label "$(state "$i")")"
    printf '      project : %s\n' "${SRC[$i]}/.git"
    printf '      backup  : %s\n' "${BAK[$i]}"
    echo
  done
  echo "Usage: gitog                    (menu: LIST / ADD / DELETE / MAN / QUIT)"
  echo "       gitog list | all | <alias> | man"
  echo "       gitog add [alias] [source] [destination]"
  echo "       gitog delete [alias]"
}

# First folder above the project that contains a .git
parent_git() {
  local d
  d=$(dirname "$1")
  while [[ $d != / ]]; do
    [[ -e $d/.git ]] && { echo "$d"; return 0; }
    d=$(dirname "$d")
  done
  return 1
}

# A git command run in a project whose .git is in the backup would act on a parent repository.
warn_parent() {
  local i p
  for i in "${!ALIAS[@]}"; do
    [[ $(state "$i") == backup ]] || continue
    if p=$(parent_git "${SRC[$i]}"); then
      echo "WARNING: the .git of \"${ALIAS[$i]}\" is in the backup, but $p contains a .git."
      echo "         A git command run in ${SRC[$i]} will act on that parent repository."
    fi
  done
}

# --- Toggle -------------------------------------------------------------------

# Toggles the routes whose indexes are given. All or nothing.
toggle() {
  local idx=("$@") i s err=0
  (( ${#idx[@]} > 0 )) || die "no route registered (use gitog add to add one)."
  declare -A states=()

  for i in "${idx[@]}"; do
    if [[ ! -d ${SRC[$i]} ]]; then
      echo "ERROR [${ALIAS[$i]}]: project folder not found: ${SRC[$i]}"
      err=1; continue
    fi
    s=$(state "$i"); states[$i]=$s
    case $s in
      both) echo "ERROR [${ALIAS[$i]}]: a .git exists in the project AND in the backup. Fix it by hand."; err=1 ;;
      none) echo "ERROR [${ALIAS[$i]}]: no .git found (neither in the project nor in the backup)."; err=1 ;;
    esac
    if [[ -e ${SRC[$i]}/.git/index.lock ]]; then
      echo "ERROR [${ALIAS[$i]}]: a git operation is in progress (index.lock)."
      err=1
    fi
  done
  (( err == 0 )) || { echo "Nothing was moved."; exit 1; }

  local first=${states[${idx[0]}]}
  for i in "${idx[@]}"; do
    if [[ ${states[$i]} != "$first" ]]; then
      echo "ERROR: the .git folders are not all in the same place:"
      for i in "${idx[@]}"; do printf '  %-12s %s\n' "${ALIAS[$i]}" "$(label "${states[$i]}")"; done
      echo "Nothing was moved. Toggle them one by one (gitog <alias>)."
      exit 1
    fi
  done

  local dir src dst f done_moves=()
  [[ $first == home ]] && dir=to_backup || dir=to_home
  for i in "${idx[@]}"; do
    if [[ $dir == to_backup ]]; then
      src="${SRC[$i]}/.git"; dst="${BAK[$i]}"
      mkdir -p -- "$(dirname "$dst")"
    else
      src="${BAK[$i]}"; dst="${SRC[$i]}/.git"
    fi
    if mv -T -- "$src" "$dst"; then
      done_moves+=("$src|$dst")
      echo "[${ALIAS[$i]}] $src  ->  $dst"
    else
      echo "ERROR: move failed for [${ALIAS[$i]}]. Undoing the moves already done..."
      for f in "${done_moves[@]}"; do mv -T -- "${f#*|}" "${f%%|*}"; done
      exit 1
    fi
  done

  if [[ $dir == to_backup ]]; then
    echo "=> MOVED TO BACKUP."
  else
    echo "=> RESTORED to the project(s)."
  fi
  warn_parent
}

# --- Add a route --------------------------------------------------------------

normalize() { # expands ~ and removes trailing slashes
  local p=$1
  p=${p/#\~/$HOME}
  while [[ $p == */ && $p != / ]]; do p=${p%/}; done
  printf '%s' "$p"
}

# Checks a source folder. Success: prints the absolute project path.
# Failure: prints the error message and returns 1.
check_src() {
  local p i
  p=$(normalize "$1")
  [[ $p == */.git ]] && p=${p%/.git}
  [[ -n $p ]]      || { echo "empty path."; return 1; }
  [[ -d $p ]]      || { echo "folder not found: $p"; return 1; }
  p=$(realpath -e -- "$p")
  [[ $p != *$'\t'* ]] || { echo "the path must not contain a tab."; return 1; }
  [[ -e $p/.git ]] || { echo "no .git in $p"; return 1; }
  for i in "${!ALIAS[@]}"; do
    [[ ${SRC[$i]} == "$p" ]] && { echo "this project already has a route: \"${ALIAS[$i]}\"."; return 1; }
  done
  echo "$p"
}

# Checks a destination for project $2 and alias $3.
# Success: prints the full path of the .git in the backup. Failure: message + 1.
check_dest() {
  local d src=$2 al=$3 bak i
  d=$(normalize "${1:-$DEFAULT_BACKUP}")
  d=$(realpath -m -- "$d")
  [[ $d != *$'\t'* ]] || { echo "the path must not contain a tab."; return 1; }
  [[ $d == "$src" || $d == "$src"/* ]] && { echo "the destination cannot be inside the project."; return 1; }
  # Name in the backup: <project>.git, or <project>__<alias>.git if already taken
  bak="$d/$(basename "$src").git"
  for i in "${!ALIAS[@]}"; do
    [[ ${BAK[$i]} == "$bak" ]] && bak="$d/$(basename "$src")__$al.git"
  done
  for i in "${!ALIAS[@]}"; do
    [[ ${BAK[$i]} == "$bak" ]] && { echo "the path $bak is already used by \"${ALIAS[$i]}\"."; return 1; }
  done
  [[ -e $bak ]] && { echo "$bak already exists on disk. Choose another destination or fix it by hand."; return 1; }
  echo "$bak"
}

# Checks an alias. Failure: prints the error message and returns 1.
check_alias() {
  if   [[ ! $1 =~ ^[a-z0-9_-]+$ ]];      then echo "invalid alias \"$1\" (letters, digits, - and _ only)."; return 1
  elif [[ $RESERVED == *" $1 "* ]];      then echo "\"$1\" is a reserved word of git_toggle."; return 1
  elif index_of "$1" >/dev/null;          then echo "the alias \"$1\" is already used."; return 1
  fi
}

# add_route [alias] [source] [destination]: whatever is not given is asked.
add_route() {
  local al_arg=${1:-} src_arg=${2:-} dest_arg=${3:-} al src dest bak out ans

  screen_clear
  echo "Add a route (Ctrl+D or \"cancel\" to go back)"

  # 1) Alias
  while true; do
    if [[ -n $al_arg ]]; then al=$al_arg
    else ask al "Route alias: " || { cancel_back; return 0; }
    fi
    al=${al,,}
    if out=$(check_alias "$al"); then break; fi
    [[ -z $al_arg ]] || die "$out"
    echo "ERROR: $out"
  done

  # 2) Location of the .git (project folder; .../project/.git is accepted too)
  while true; do
    if [[ -n $src_arg ]]; then src=$src_arg
    else ask src "Location of the .git (project folder): " || { cancel_back; return 0; }
    fi
    if out=$(check_src "$src"); then src=$out; break; fi
    [[ -z $src_arg ]] || die "$out"
    echo "ERROR: $out"
  done

  # 3) Destination (backup folder)
  while true; do
    if [[ -n $dest_arg ]]; then dest=$dest_arg
    else ask dest "Destination (backup folder) [Enter = $DEFAULT_BACKUP]: " || { cancel_back; return 0; }
    fi
    if out=$(check_dest "$dest" "$src" "$al"); then bak=$out; break; fi
    [[ -z $dest_arg ]] || die "$out"
    echo "ERROR: $out"
  done

  echo
  echo "New route:"
  echo "  alias   : $al"
  echo "  project : $src/.git"
  echo "  backup  : $bak"
  ask ans "Add this route? (no .git is moved now) [y/N]: " || { cancel_back; return 0; }
  [[ ${ans,,} == y || ${ans,,} == yes ]] || { cancel_back; return 0; }

  screen_leave
  ALIAS+=("$al"); SRC+=("$src"); BAK+=("$bak")
  save_routes
  echo "=> Route \"$al\" added: $src/.git  <->  $bak"
  echo "   To toggle it: gitog $al"
}

# --- Delete a route -----------------------------------------------------------

delete_route() {
  local al=${1:-} i ans
  if [[ -z $al ]]; then
    screen_clear
    (( ${#ALIAS[@]} > 0 )) || { echo "No route registered."; pause; cancel_back; return 0; }
    local list=("${!ALIAS[@]}") items=("CANCEL")
    for i in "${list[@]}"; do
      items+=("$(printf '%-12s %s  [%s]' "${ALIAS[$i]}" "${SRC[$i]}" "$(label "$(state "$i")")")")
    done
    echo "Which route do you want to delete? (the .git will not be moved)"
    menu_select 0 "Backspace/Esc = back" "${items[@]}" || { cancel_back; return 0; }
    (( SEL > 0 )) || { cancel_back; return 0; }
    echo
    al=${ALIAS[${list[$((SEL - 1))]}]}
  fi
  al=${al,,}
  i=$(index_of "$al") || die "unknown route: $al"

  if [[ $(state "$i") == backup ]]; then
    echo "WARNING: this .git is currently in the backup: ${BAK[$i]}"
    echo "         After deleting the route, git_toggle will not be able to put it back:"
    echo "         you will have to move it by hand to ${SRC[$i]}/.git"
  fi
  ask ans "Delete the route \"$al\"? (the .git is not moved) [y/N]: " || { cancel_back; return 0; }
  [[ ${ans,,} == y || ${ans,,} == yes ]] || { cancel_back; return 0; }

  screen_leave
  unset "ALIAS[$i]" "SRC[$i]" "BAK[$i]"
  save_routes
  echo "=> Route \"$al\" deleted (the .git was not moved)."
}

# --- Menus --------------------------------------------------------------------

list_menu() {
  local i list=("${!ALIAS[@]}") items=("CANCEL" "ALL       (every .git)")
  for i in "${list[@]}"; do
    items+=("$(printf '%-9s %s  [%s]' "${ALIAS[$i]}" "${SRC[$i]}" "$(label "$(state "$i")")")")
  done
  screen_clear
  echo "Which .git do you want to toggle?"
  menu_select 0 "Backspace/Esc = back" "${items[@]}" || { cancel_back; return 0; }
  case $SEL in
    0) cancel_back ;;
    1) screen_leave; toggle "${list[@]}" ;;
    *) screen_leave; toggle "${list[$((SEL - 2))]}" ;;
  esac
}

main_menu() {
  local items=(
    "LIST     (toggle one or all .git)"
    "ADD      (add a route)"
    "DELETE   (delete a route, the .git is not moved)"
    "MAN      (show the routes and where each .git is)"
    "QUIT"
  )
  while true; do
    screen_clear
    echo "What do you want to do?"
    if ! menu_select 1 "Esc = quit" "${items[@]}"; then
      [[ $MENU_KEY == back ]] && continue      # Backspace: nothing before the main menu
      screen_leave; exit 0
    fi
    CANCELLED=0
    case $SEL in
      0) list_menu ;;
      1) add_route ;;
      2) delete_route ;;
      3) screen_clear; show_man; pause; echo; continue ;;   # display only: back to this menu
      4) screen_leave; exit 0 ;;
    esac
    # Back to this menu only if the sub-menu was cancelled; otherwise we are done.
    (( CANCELLED == 1 )) || return 0
    (( ALT == 1 )) || echo
  done
}

# --- Entry point --------------------------------------------------------------

init_conf
load_routes

arg=${1:-}
cmd=${arg,,}
case $cmd in
  ""|list|add)      screen_enter ;;
  delete|remove|rm) [[ -n ${2:-} ]] || screen_enter ;;
esac
case $cmd in
  "")               main_menu ;;
  list)             list_menu ;;
  all)              toggle "${!ALIAS[@]}" ;;
  man|help)         show_man ;;
  add)              add_route "${2:-}" "${3:-}" "${4:-}" ;;
  delete|remove|rm) delete_route "${2:-}" ;;
  *)
    if i=$(index_of "$cmd"); then
      toggle "$i"
    else
      echo "Unknown argument: $arg"; echo; show_man; exit 1
    fi ;;
esac
