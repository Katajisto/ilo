#scope_module

// Sound_Player is only the output device: its mixer does not run.
sound_start :: () {
    if !game_sound  return;
    config : Sound_Player.Sound_Player_Config;
    config.update_from_a_thread = false;
    sound_is_on = Sound_Player.sound_player_init(config);
}

sound_update :: () {
    if !sound_is_on  return;

    channels    := Sound_Player.backend.num_channels;
    frame_bytes : s64 = channels * size_of(s16);

    BUFFERED_FRAMES :: SOUND_RATE / 20;
    buffered_bytes, minimum_bytes := Sound_Player.backend_count_buffered_bytes();
    frames := (max(BUFFERED_FRAMES * frame_bytes, minimum_bytes) - buffered_bytes) / frame_bytes;
    if frames <= 0  return;

    regions, ok := Sound_Player.backend_lock_fill_regions(frames * frame_bytes);
    if !ok  return;

    samples := NewArray((regions.buffer0.count + regions.buffer1.count) / frame_bytes * 2, s16,, temp);
    game_sound(samples);
    from := samples.data;

    for region : string.[regions.buffer0, regions.buffer1] {
        memset(region.data, 0, region.count);
        out := cast(*s16) region.data;
        for 0..region.count / frame_bytes - 1 {
            out[0] = from[0];
            out[1] = from[1];
            out  += channels;
            from += 2;
        }
    }

    Sound_Player.backend_release_fill_regions(regions);
}

#scope_file

#import "Basic";
Sound_Player :: #import "Sound_Player";

sound_is_on : bool;
