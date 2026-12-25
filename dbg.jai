// Debug tools for the engine.

Rendering_Layer :: enum {
    DEFAULT;
    ALBEDO;
    NORMALS;
    DEPTH;
}

Debug_State :: struct {
    rendering_layer : Rendering_Layer = .DEFAULT;
}

g_debug_state : Debug_State;

tick_debug_rendering_layer :: () {
    if key_pressed[Key.F1]  g_debug_state.rendering_layer = .DEFAULT;
    if key_pressed[Key.F2]  g_debug_state.rendering_layer = .ALBEDO;
    if key_pressed[Key.F3]  g_debug_state.rendering_layer = .NORMALS;
    if key_pressed[Key.F4]  g_debug_state.rendering_layer = .DEPTH;
}

tick_debug_tools :: () {
    if !DEBUG_BUILD then return;
    tick_debug_rendering_layer();
}
