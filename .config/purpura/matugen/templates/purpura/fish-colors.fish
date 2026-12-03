# Written by matugen for purpura's Purpura palette style (Settings > General >
# Style) - don't edit, it's rewritten on every change. The template is
# ~/.config/purpura/matugen/templates/purpura/fish-colors.fish.
#
# purpura.sh runs this with fish. They're universal variables, so every open
# fish takes them at once. The accent and lighter and darker shades of it on
# the terminal's black; red for errors, and git's usual green, yellow and blue.

# ---------------- syntax ----------------
set -U fish_color_normal normal
set -U fish_color_command {{ colors.source_color.default.hex_stripped }}
set -U fish_color_keyword {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_param normal
set -U fish_color_option {{ colors.source_color.default.hex_stripped | set_lightness: 80.0 }}
set -U fish_color_quote {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_redirection {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_end {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_operator {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_escape {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_error ff5555
set -U fish_color_comment {{ colors.source_color.default.hex_stripped | set_lightness: 40.0 }}
set -U fish_color_autosuggestion {{ colors.source_color.default.hex_stripped | set_lightness: 40.0 }}
set -U fish_color_valid_path --underline
set -U fish_color_cwd {{ colors.source_color.default.hex_stripped }}
set -U fish_color_cwd_root ff5555
set -U fish_color_user {{ colors.source_color.default.hex_stripped }}
set -U fish_color_host {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U fish_color_host_remote {{ colors.source_color.default.hex_stripped | set_lightness: 80.0 }}
set -U fish_color_status ff5555
set -U fish_color_cancel ff5555
set -U fish_color_history_current --bold
set -U fish_color_selection --background={{ colors.source_color.default.hex_stripped | set_lightness: 19.0 }}
set -U fish_color_search_match --background={{ colors.source_color.default.hex_stripped | set_lightness: 26.0 }}

# ---------------- completion pager ----------------
set -U fish_pager_color_progress {{ colors.source_color.default.hex_stripped | set_lightness: 80.0 }}
set -U fish_pager_color_prefix {{ colors.source_color.default.hex_stripped }} --bold --underline
set -U fish_pager_color_completion normal
set -U fish_pager_color_description {{ colors.source_color.default.hex_stripped | set_lightness: 50.0 }}
set -U fish_pager_color_selected_background --background={{ colors.source_color.default.hex_stripped | set_lightness: 19.0 }}

# ---------------- the tide prompt ----------------
set -U tide_pwd_color_anchors {{ colors.source_color.default.hex_stripped }}
set -U tide_pwd_color_dirs {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U tide_pwd_color_truncated_dirs {{ colors.source_color.default.hex_stripped | set_lightness: 40.0 }}
set -U tide_character_color {{ colors.source_color.default.hex_stripped }}
set -U tide_character_color_failure ff5555
set -U tide_status_color 50fa7b
set -U tide_status_color_failure ff5555
set -U tide_git_color_branch 50fa7b
set -U tide_git_color_upstream 50fa7b
set -U tide_git_color_stash 50fa7b
set -U tide_git_color_dirty f1fa8c
set -U tide_git_color_staged f1fa8c
set -U tide_git_color_untracked 6c8cff
set -U tide_git_color_conflicted ff5555
set -U tide_git_color_operation ff5555
set -U tide_cmd_duration_color {{ colors.source_color.default.hex_stripped | set_lightness: 50.0 }}
set -U tide_time_color {{ colors.source_color.default.hex_stripped | set_lightness: 50.0 }}
set -U tide_jobs_color 50fa7b
set -U tide_context_color_default {{ colors.source_color.default.hex_stripped | set_lightness: 70.0 }}
set -U tide_context_color_ssh {{ colors.source_color.default.hex_stripped | set_lightness: 80.0 }}
set -U tide_context_color_root ff5555
set -U tide_prompt_color_frame_and_connection {{ colors.source_color.default.hex_stripped | set_lightness: 19.0 }}
set -U tide_prompt_color_separator_same_color {{ colors.source_color.default.hex_stripped | set_lightness: 40.0 }}
