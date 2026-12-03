# Written by matugen from purpura's accent color (Settings > General > Style)
# - don't edit, it's rewritten on every change. The template is
# ~/.config/purpura/matugen/templates/fish-colors.fish.
#
# purpura.sh runs this with fish. They're universal variables, so every open
# fish takes them at once - its syntax colors as you type, and the tide
# prompt from the next prompt on.

# ---------------- syntax ----------------
set -U fish_color_normal normal
set -U fish_color_command {{ colors.primary.default.hex_stripped }}
set -U fish_color_keyword {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_param {{ colors.on_surface.default.hex_stripped }}
set -U fish_color_option {{ colors.on_surface_variant.default.hex_stripped }}
set -U fish_color_quote {{ colors.secondary.default.hex_stripped }}
set -U fish_color_redirection {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_end {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_operator {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_escape {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_error {{ colors.error.default.hex_stripped }}
set -U fish_color_comment {{ colors.outline.default.hex_stripped }}
set -U fish_color_autosuggestion {{ colors.outline.default.hex_stripped }}
set -U fish_color_valid_path --underline
set -U fish_color_cwd {{ colors.source_color.default.hex_stripped }}
set -U fish_color_cwd_root {{ colors.error.default.hex_stripped }}
set -U fish_color_user {{ colors.primary.default.hex_stripped }}
set -U fish_color_host {{ colors.secondary.default.hex_stripped }}
set -U fish_color_host_remote {{ colors.tertiary.default.hex_stripped }}
set -U fish_color_status {{ colors.error.default.hex_stripped }}
set -U fish_color_cancel {{ colors.error.default.hex_stripped }}
set -U fish_color_history_current --bold
set -U fish_color_selection --background={{ colors.primary_container.default.hex_stripped }}
set -U fish_color_search_match --background={{ colors.secondary_container.default.hex_stripped }}

# ---------------- completion pager ----------------
set -U fish_pager_color_progress {{ colors.on_surface_variant.default.hex_stripped }}
set -U fish_pager_color_prefix {{ colors.primary.default.hex_stripped }} --bold --underline
set -U fish_pager_color_completion {{ colors.on_surface.default.hex_stripped }}
set -U fish_pager_color_description {{ colors.outline.default.hex_stripped }}
set -U fish_pager_color_selected_background --background={{ colors.primary_container.default.hex_stripped }}

# ---------------- the tide prompt ----------------
set -U tide_pwd_color_anchors {{ colors.primary.default.hex_stripped }}
set -U tide_pwd_color_dirs {{ colors.source_color.default.hex_stripped }}
set -U tide_pwd_color_truncated_dirs {{ colors.outline.default.hex_stripped }}
set -U tide_character_color {{ colors.source_color.default.hex_stripped }}
set -U tide_character_color_failure {{ colors.error.default.hex_stripped }}
set -U tide_status_color {{ colors.green.default.hex_stripped }}
set -U tide_status_color_failure {{ colors.error.default.hex_stripped }}
set -U tide_git_color_branch {{ colors.green.default.hex_stripped }}
set -U tide_git_color_upstream {{ colors.green.default.hex_stripped }}
set -U tide_git_color_stash {{ colors.green.default.hex_stripped }}
set -U tide_git_color_dirty {{ colors.yellow.default.hex_stripped }}
set -U tide_git_color_staged {{ colors.yellow.default.hex_stripped }}
set -U tide_git_color_untracked {{ colors.blue.default.hex_stripped }}
set -U tide_git_color_conflicted {{ colors.error.default.hex_stripped }}
set -U tide_git_color_operation {{ colors.error.default.hex_stripped }}
set -U tide_cmd_duration_color {{ colors.outline.default.hex_stripped }}
set -U tide_time_color {{ colors.outline.default.hex_stripped }}
set -U tide_jobs_color {{ colors.green.default.hex_stripped }}
set -U tide_context_color_default {{ colors.secondary.default.hex_stripped }}
set -U tide_context_color_ssh {{ colors.tertiary.default.hex_stripped }}
set -U tide_context_color_root {{ colors.error.default.hex_stripped }}
set -U tide_prompt_color_frame_and_connection {{ colors.outline_variant.default.hex_stripped }}
set -U tide_prompt_color_separator_same_color {{ colors.outline.default.hex_stripped }}
