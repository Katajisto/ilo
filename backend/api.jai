#scope_export

WIDTH  :: 480;
HEIGHT :: 270; 

STEP_SECONDS :: 1.0 / 480.0;

ilo_init :: () {
    screen      = make_image(WIDTH, HEIGHT);
    init_buffers();
    load_animation_atlas_from_pack();
    load_worlds_from_pack();
}

// update runs at a fixed STEP_SECONDS. draw runs once on each display refresh and must not change game state.
// sound runs after draw and must fill all samples: left, right, left, right, at SOUND_RATE.
// On WASM, run returns at once and the browser calls into Ilo after that.
run :: (title : string, update : (), draw : (), sound : (samples : [] s16) = null) {
    game_update = update;
    game_draw   = draw;
    game_sound  = sound;
    pack        = impl_load_pack();
    if pack  Simple_Package.init_from_memory(*package, pack, "data.pack");
    ilo_init();
    impl_run(title);
}

SOUND_RATE :: 44100;

// Both backends use these values: see native_key and KEYS in ilo.js. Letters and digits are ASCII.
Key :: enum u8 {
    BACKSPACE    :: 8;
    TAB          :: 9;
    ENTER        :: 13;
    SPACE        :: 32;
    _0 :: 48; _1; _2; _3; _4; _5; _6; _7; _8; _9;
    A  :: 65; B; C; D; E; F; G; H; I; J; K; L; M; N; O; P; Q; R; S; T; U; V; W; X; Y; Z;
    UP           :: 128;
    DOWN         :: 129;
    LEFT         :: 130;
    RIGHT        :: 131;
    SHIFT        :: 132;
    CTRL         :: 133;
    ALT          :: 134;
    MOUSE_LEFT   :: 135;
    MOUSE_MIDDLE :: 136;
    MOUSE_RIGHT  :: 137;
    F1 :: 138; F2; F3; F4;
}

key_down    : [256] bool;
key_pressed : [256] bool; // True in one update for each press.

// In screen pixels, capped to the screen.
mouse_x : s32;
mouse_y : s32;

// Game time in seconds: STEP_SECONDS more for each update.
time : float64;

// A file from the assets folder, by its path in that folder, for example "sprites/player.qoi".
pack_file :: (name : string) -> data : [] u8, found : bool {
    found, entry := table_find(*package.lookup, name);
    if !found  return .[], false;
    return entry.data, true;
}

#scope_module

screen     : Image;
pack       : [] u8;
game_sound : (samples : [] s16);

set_key :: (key : Key, down : bool) {
    if down && !key_down[key]  key_pressed[key] = true;
    key_down[key] = down;
}

release_all_keys :: () {
    for * key_down  it.* = false;
}

tick :: (now_seconds : float64) {
    mouse_x = clamp(mouse_x, 0, WIDTH  - 1);
    mouse_y = clamp(mouse_y, 0, HEIGHT - 1);

    if has_ticked {
        accumulator += min(now_seconds - last_tick_seconds, MAX_CATCH_UP_SECONDS);
        while accumulator >= STEP_SECONDS {
            engine_tick();
            game_update();
            time += STEP_SECONDS;
            for * key_pressed  it.* = false;
            accumulator -= STEP_SECONDS;
        }
    }
    has_ticked        = true;
    last_tick_seconds = now_seconds;
    engine_draw();

    for * screen.pixels  it.* |= 0xFF00_0000;
}

#scope_file

#import "Basic";
#import "Hash_Table";
Simple_Package :: #import,file "../modules/Simple_Package.jai";

MAX_CATCH_UP_SECONDS :: 0.1;

engine_draw :: () {
    t0 := current_time_monotonic();
    game_draw();
    t1 := current_time_monotonic();
    render_buffers_to_screen();
    t2 := current_time_monotonic();    
    print("frametime: %µs, game_draw: %µs, shading: %µs\n", to_microseconds(t2-t0), to_microseconds(t1-t0), to_microseconds(t2-t1));
}

engine_tick :: () {
    tick_debug_tools();
}

package : Simple_Package.Load_Package;

game_update       : ();
game_draw         : ();
has_ticked        : bool;
last_tick_seconds : float64;
accumulator       : float64;
