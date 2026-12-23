"""
Unity tool schemas organized by category.

Categories allow task-aware tool filtering: only expose tools relevant
to the current request rather than all 235+ tools simultaneously.

    Task flow:
    User message
        │
        ▼
    ┌──────────────────────────┐
    │  keyword → category map  │
    │  "animate", "blend tree" │──► animation group
    │  "red", "material"       │──► materials group
    └──────────────────────────┘
        │
        ▼
    get_tools_for_request(message) → filtered list
    (always includes ALWAYS_INCLUDED + matched groups)
"""

import os
from typing import Dict, List, Set

from .animation import CATEGORY as ANIMATION_CATEGORY
from .animation import TOOLS as ANIMATION_TOOLS
from .asset_pipeline import CATEGORY as ASSET_PIPELINE_CATEGORY
from .asset_pipeline import TOOLS as ASSET_PIPELINE_TOOLS
from .build import CATEGORY as BUILD_CATEGORY
from .build import TOOLS as BUILD_TOOLS
from .camera import CATEGORY as CAMERA_CATEGORY
from .camera import TOOLS as CAMERA_TOOLS
from .core import CATEGORY as CORE_CATEGORY
from .core import TOOLS as CORE_TOOLS
from .ik import CATEGORY as IK_CATEGORY
from .ik import TOOLS as IK_TOOLS
from .input_system import CATEGORY as INPUT_CATEGORY
from .input_system import TOOLS as INPUT_TOOLS
from .lighting import CATEGORY as LIGHTING_CATEGORY
from .lighting import TOOLS as LIGHTING_TOOLS
from .materials import CATEGORY as MATERIAL_CATEGORY
from .materials import TOOLS as MATERIAL_TOOLS
from .physics import CATEGORY as PHYSICS_CATEGORY
from .physics import TOOLS as PHYSICS_TOOLS
from .prefabs import CATEGORY as PREFAB_CATEGORY
from .prefabs import TOOLS as PREFAB_TOOLS
from .profiler import CATEGORY as PROFILER_CATEGORY
from .profiler import TOOLS as PROFILER_TOOLS
from .runtime import CATEGORY as RUNTIME_CATEGORY
from .runtime import TOOLS as RUNTIME_TOOLS
from .scene import CATEGORY as SCENE_CATEGORY
from .scene import TOOLS as SCENE_TOOLS
from .scripting import CATEGORY as SCRIPTING_CATEGORY
from .scripting import TOOLS as SCRIPTING_TOOLS
from .terrain_nav import CATEGORY as TERRAIN_NAV_CATEGORY
from .terrain_nav import TOOLS as TERRAIN_NAV_TOOLS
from .ui import CATEGORY as UI_CATEGORY
from .ui import TOOLS as UI_TOOLS
from .vfx_audio import CATEGORY as VFX_AUDIO_CATEGORY
from .vfx_audio import TOOLS as VFX_AUDIO_TOOLS

# All categories in priority order (core always first). asset_pipeline is
# included by default but suppressed when GLADEKIT_MCP_DISABLE_ASSET_PIPELINE=1
# (matches the existing GLADEKIT_MCP_SUPPRESS_BRIDGE_WARNING pattern). Studios
# working in a curated-asset workflow set this to keep the agent from offering
# external downloads.
_ASSET_PIPELINE_DISABLED = os.environ.get("GLADEKIT_MCP_DISABLE_ASSET_PIPELINE", "").strip().lower() in {
    "1",
    "true",
    "yes",
    "on",
}

ALL_CATEGORIES = [
    (CORE_CATEGORY, CORE_TOOLS),
    (SCENE_CATEGORY, SCENE_TOOLS),
    (SCRIPTING_CATEGORY, SCRIPTING_TOOLS),
    (PREFAB_CATEGORY, PREFAB_TOOLS),
    (MATERIAL_CATEGORY, MATERIAL_TOOLS),
    (LIGHTING_CATEGORY, LIGHTING_TOOLS),
    (VFX_AUDIO_CATEGORY, VFX_AUDIO_TOOLS),
    (ANIMATION_CATEGORY, ANIMATION_TOOLS),
    (IK_CATEGORY, IK_TOOLS),
    (PHYSICS_CATEGORY, PHYSICS_TOOLS),
    (PROFILER_CATEGORY, PROFILER_TOOLS),
    (CAMERA_CATEGORY, CAMERA_TOOLS),
    (UI_CATEGORY, UI_TOOLS),
    (INPUT_CATEGORY, INPUT_TOOLS),
    (TERRAIN_NAV_CATEGORY, TERRAIN_NAV_TOOLS),
    (BUILD_CATEGORY, BUILD_TOOLS),
    (RUNTIME_CATEGORY, RUNTIME_TOOLS),
]
if not _ASSET_PIPELINE_DISABLED:
    ALL_CATEGORIES.append((ASSET_PIPELINE_CATEGORY, ASSET_PIPELINE_TOOLS))

# ── Tool risk sets ────────────────────────────────────────────────────────────
# The registry turns these into MCP annotations. Hints describe; they do not
# enforce anything, so a wrong entry here is a wrong promise to the client.
#
# UNITY_READ_ONLY_TOOLS gets `readOnlyHint`, which lets a client run the call
# without a confirmation prompt. It mirrors the proxy's READ_ONLY_TOOLS
# (proxy/app/core/constants.py) for every tool described here, with two
# deliberate differences, both pinned by proxy/tests/test_read_only_parity.py:
#   - start_profiler, stop_profiler and enable_frame_debugger are left out. They
#     change no project file, but they do switch editor state.
#   - think is added. It only echoes, and the proxy never needed it listed.
#
# Leave a tool out when unsure: an unlabelled tool costs a prompt, a wrongly
# labelled one lets a client change the project without asking.
UNITY_READ_ONLY_TOOLS: frozenset = frozenset(
    {
        # Reasoning / session
        "think",
        "request_user_input",
        "get_session_summary",
        # Scene & GameObjects
        "get_scene_hierarchy",
        "get_gameobject_info",
        "get_gameobject_components",
        "get_component_inspector_properties",
        "get_selection",
        "find_game_objects",
        "list_children",
        "get_prefab_info",
        "list_scenes_in_build",
        # Scripts
        "get_script_content",
        "find_scripts",
        "search_scripts",
        "find_references",
        "find_component_usages",
        # Assets & materials
        "check_asset_exists",
        "list_assets",
        "list_materials",
        "get_material_usage",
        "find_materials_by_shader",
        "get_shader_info",
        "list_available_shaders",
        # Lighting, rendering & quality
        "get_light_info",
        "get_render_settings",
        "get_lighting_settings",
        "get_quality_settings",
        "get_render_pipeline_asset_settings",
        # Camera, VFX & audio
        "get_camera_properties",
        "get_cinemachine_virtual_camera_properties",
        "get_particle_system_properties",
        "get_audio_source_properties",
        # Physics
        "get_rigidbody_properties",
        "get_character_controller_properties",
        "get_collider_properties",
        "get_collision_matrix",
        "raycast",
        "linecast",
        "overlap_sphere",
        "overlap_box",
        "sphere_cast",
        "box_cast",
        "get_tilemap_info",
        # UI
        "list_ui_hierarchy",
        "get_ui_element_info",
        "find_ui_elements_by_type",
        "check_ui_element_exists",
        "get_ui_event_handlers",
        # Animation & IK
        "get_animation_clip_info",
        "get_animation_clip_curves",
        "get_animation_events",
        "get_sprite_animation_info",
        "get_animator_controller_info",
        "get_animator_state_info",
        "get_animator_transition_info",
        "get_animator_layer_info",
        "get_animator_parameter_info",
        "get_blend_tree_info",
        "get_ik_target_info",
        "get_ik_weight",
        # NavMesh
        "get_navmesh_areas",
        "get_navmesh_info",
        "get_navmesh_bounds",
        "calculate_navmesh_path",
        "sample_navmesh_position",
        # Profiler samples
        "get_frame_timing",
        "get_memory_stats",
        "get_gc_allocations",
        "get_profiler_counters",
        "get_frame_debugger_events",
        # Input
        "get_input_system_info",
        "list_legacy_input_axes",
        # Console, runtime & vision
        "get_unity_console_logs",
        "get_runtime_events",
        "get_play_mode_state",
        "get_playability_probe_result",
        "look_at_game_view",
        # Build status
        "get_build_info",
        "get_build_status",
        # Asset pipeline (search + sidecar listing; import_asset writes)
        "find_asset",
        "list_imported_assets",
    }
)

# UNITY_DESTRUCTIVE_TOOLS gets `destructiveHint`: tools whose job is to take
# something out of the project. The MCP spec already assumes an unannotated tool
# may be destructive, so this only states it outright for clients that act on
# explicit labels. Tools that can overwrite (modify_script, set_*) stay
# unlabelled and keep that default.
UNITY_DESTRUCTIVE_TOOLS: frozenset = frozenset(
    {
        "clear_navmesh",
        "delete_animation_clip",
        "delete_animator_controller",
        "delete_asset",
        "destroy_game_object",
        "destroy_game_object_batch",
        "remove_animation_clip_curves",
        "remove_animation_event",
        "remove_animator_parameter",
        "remove_animator_state",
        "remove_animator_state_machine",
        "remove_animator_transition",
        "remove_blend_tree_child",
        "remove_component",
        "remove_prefab_child",
        "remove_prefab_component",
        "remove_ui_event",
        "reset_eval_state",
    }
)

# Categories always included regardless of request content
ALWAYS_INCLUDED = {"core", "scene", "scripting"}


def get_unity_tool_schemas() -> List[Dict]:
    """Return all tool schemas (maintains original API for backwards compatibility)."""
    all_tools = []
    for _, tools in ALL_CATEGORIES:
        all_tools.extend(tools)
    return all_tools


def get_tool_categories() -> List[Dict]:
    """Return category metadata for all categories."""
    return [cat for cat, _ in ALL_CATEGORIES]


def get_tools_for_categories(category_names: Set[str]) -> List[Dict]:
    """Return tools for the given category names + always-included categories."""
    active = category_names | ALWAYS_INCLUDED
    result = []
    for cat, tools in ALL_CATEGORIES:
        if cat["name"] in active:
            result.extend(tools)
    return result


def get_category_for_tool(tool_name: str) -> str:
    """Return the category name for a given tool name."""
    for cat, tools in ALL_CATEGORIES:
        for tool in tools:
            if tool.get("function", {}).get("name") == tool_name:
                return cat["name"]
    return "core"
