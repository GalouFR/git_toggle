# git_toggle

Move `.git` folders to a safe place and back with a single command (toggle): `gitog`.

While a project's `.git` is in the backup folder, the project is no longer a git repository:
git commands (and tools that rely on them) cannot read or change its history.
Run the command again to put the `.git` back.

Each `.git` is registered as a **route**: an alias, the project folder, and the path of the `.git` in the backup.

## Requirements

- Linux only
- bash 4 or newer, GNU coreutils (`mv -T`, `realpath`) — standard on every Linux distribution

## Installation

```bash
cd git_toggle        # the folder that contains install.sh
bash install.sh
```

The installer:

1. copies `git_toggle.sh` to `~/.local/bin/gitog` (asks before replacing an existing one);
2. asks for the default backup folder (Enter = `~/git_toggle_backup`) and saves it;
3. adds `~/.local/bin` to your `PATH` in `~/.bashrc` if needed (asks first).

It moves no `.git` and changes nothing else. Then open a new terminal and type `gitog`.

## Usage

```
gitog                                   interactive menu
gitog list                              toggle menu (CANCEL, ALL, then each route)
gitog all                               toggle every .git
gitog <alias>                           toggle the .git of that route
gitog man                               show the routes, their state and paths
gitog add [alias] [source] [dest]       add a route (whatever is not given is asked)
gitog delete [alias]                    delete a route (remove and rm work too)
```

### Interactive menu

```
What do you want to do?
> 1) LIST     (toggle one or all .git)
  2) ADD      (add a route)
  3) DELETE   (delete a route, the .git is not moved)
  4) MAN      (show the routes and where each .git is)
  5) QUIT
```

| Key | Action |
|---|---|
| Up / Down (or `k` / `j`) | move the selection |
| Enter | choose the selected entry |
| a number | choose that entry directly |
| Backspace | back to the previous menu (does nothing in the main menu) |
| Esc / `q` / Ctrl+D | back to the previous menu; in the main menu: quit |

- In the sub-menus (LIST, DELETE), `0) CANCEL` is the first entry and goes back to the main menu.
- The menus run in the terminal's alternate screen (like `less`): nothing is left in your terminal
  history, only the final result (the moves, the route added or deleted, or an error).
- In the ADD questions, Tab completes paths; Ctrl+D or typing `cancel` goes back to the main menu.
- Without a real terminal (e.g. input from a pipe), the menus fall back to typing a number + Enter.

### Adding a route

```bash
gitog add myproject ~/code/myproject ~/safe/git_backup
```

or just `gitog add` and answer the questions in this order:

1. **alias** — lowercase letters, digits, `-` and `_`; must be unique and not a reserved word
   (`all list man help add delete remove rm cancel quit`);
2. **location of the .git** — the project folder (`.../project/.git` is accepted too);
3. **destination** — the backup folder (Enter = the default backup folder).

The `.git` is stored in the backup as `<project>.git`. If that name is already used by another
route in the same folder, it becomes `<project>__<alias>.git`, so two `.git` never get mixed up.

Adding a route moves nothing. Toggle it afterwards with `gitog <alias>`.

### Deleting a route

`gitog delete` shows the list of routes; pick one and confirm. The `.git` is **never** moved.
If the `.git` is in the backup at that moment, you are warned: you will have to move it back by hand.

## Configuration

Files in `~/.config/git_toggle/` (or `$XDG_CONFIG_HOME/git_toggle/`):

| File | Content |
|---|---|
| `routes.tsv` | one route per line: `alias <TAB> project folder <TAB> path of the .git in the backup` |
| `default_backup` | one line: the default destination proposed by ADD |

The default destination is chosen in this order:

1. the `GIT_TOGGLE_BACKUP` environment variable;
2. the `default_backup` file;
3. `~/git_toggle_backup`.

The paths in `routes.tsv` are absolute: do not copy this file to another computer, add the routes again there.

## Safety checks

`git_toggle` moves nothing (and says so) when:

- a `.git` exists both in the project **and** in the backup;
- a `.git` is found neither in the project nor in the backup;
- a git operation is in progress (`.git/index.lock`);
- with `all`, the `.git` folders are not all on the same side (toggle them one by one instead).

Moves never overwrite anything (`mv -T`). If one move of a group fails, the moves already done are undone.

## Good to know

- **Parent repository**: if a folder *above* a project also contains a `.git`, then while the project's
  `.git` is in the backup, a git command run in the project acts on that parent repository.
  `git_toggle` prints a warning when this happens. Register the parent as a route too if needed.
- **Nested `.git`** (e.g. packages installed from git in `vendor/`) are not moved unless you add them as routes.
- **Same disk**: keep the backup folder on the same disk as the projects. Across disks, `mv` copies
  then deletes, which is slower and could leave a partial `.git` if interrupted.
- Your IDE will show no repository while the `.git` is in the backup. This is expected.

## Uninstall

```bash
rm ~/.local/bin/gitog
rm -r ~/.config/git_toggle      # routes and settings
```

Before that, make sure every `.git` is back in its project (`gitog man`).
If `install.sh` added `~/.local/bin` to your `PATH`, you can remove the `# git_toggle` lines from `~/.bashrc`.

## License

MIT — see [LICENSE](LICENSE).
