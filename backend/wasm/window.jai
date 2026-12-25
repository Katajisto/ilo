#scope_module

#import "Basic";

ilo_wasm_start   :: (title_count : s64, title_data : *u8) #foreign;
ilo_wasm_present :: (pixels : *u32, width : s32, height : s32) #foreign;
ilo_wasm_pack_size :: () -> s64 #foreign;
ilo_wasm_pack_copy :: (destination : *u8) #foreign;
ilo_wasm_sound_frames_wanted :: () -> s32 #foreign;
ilo_wasm_sound_play          :: (samples : *s16, frames : s32) #foreign;

impl_load_pack :: () -> [] u8 {
    size := ilo_wasm_pack_size();
    if size == 0 {
        log_error("Ilo: cannot read the pack 'data.pack'.\n");
        return .[];
    }
    data := NewArray(size, u8, initialized = false);
    ilo_wasm_pack_copy(data.data);
    return data;
}

game_context : #Context;

impl_run :: (title : string) {
    game_context = context;
    ilo_wasm_start(title.count, title.data);
}

#scope_export

#program_export
ilo_wasm_frame :: (now_milliseconds : float64) #c_call {
    push_context game_context {
        tick(now_milliseconds / 1000);
        sound_update();
        ilo_wasm_present(screen.pixels.data, screen.width, screen.height);
        reset_temporary_storage();
    }
}

#program_export
ilo_wasm_key :: (key : s32, down : s32) #c_call {
    push_context game_context {
        set_key(xx key, down != 0);
    }
}

#program_export
ilo_wasm_release_all_keys :: () #c_call {
    push_context game_context {
        release_all_keys();
    }
}

#program_export
ilo_wasm_mouse :: (x : s32, y : s32) #c_call {
    mouse_x = x;
    mouse_y = y;
}

#scope_file

sound_update :: () {
    if !game_sound  return;
    frames := ilo_wasm_sound_frames_wanted();
    if frames <= 0  return;

    samples := NewArray(frames * 2, s16,, temp);
    game_sound(samples);
    ilo_wasm_sound_play(samples.data, frames);
}
