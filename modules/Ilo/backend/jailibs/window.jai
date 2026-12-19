#scope_module

#import "Basic";
#import "Math";
#import "Window_Creation";
#import "Input";
Simp :: #import "Simp";
GL   :: #import "GL";

window           : Window_Type;
screen_texture   : Simp.Texture;
prescale_texture : Simp.Texture;

impl_run :: (title : string) {
    window = create_window(WIDTH * 2, HEIGHT * 2, title);
    Simp.prepare_window(window, wanted_msaa = 1);
    enable_vsync();
    sound_start();

    while true {
        iteration_start := seconds_since_init();

        update_window_events();

        for get_window_resizes()  Simp.update_window(it.window);

        for events_this_frame {
            if it.type == .QUIT  return;
            if it.type == .KEYBOARD && it.key_pressed && it.key_code == .ESCAPE  return;
            if it.type == .KEYBOARD {
                key := native_key(it.key_code);
                if key  set_key(key, it.key_pressed != 0);
            }
        }

        if had_focus && !input_application_has_focus  release_all_keys();
        had_focus = input_application_has_focus;

        pointer_x, pointer_y, pointer_ok := get_mouse_pointer_position(window, false);
        if pointer_ok {
            mouse_x = xx floor((pointer_x - view_x) / view_scale);
            mouse_y = xx floor((pointer_y - view_y) / view_scale);
        }

        tick(iteration_start);
        sound_update();
        present();
        reset_temporary_storage();

        // If vsync did not block (hidden macOS window, no swap interval), do not use a full core.
        // Below one refresh of a 144 Hz display, so the guard does not skip a vsync there.
        MIN_ITERATION_SECONDS :: 1.0 / 240.0;
        elapsed := seconds_since_init() - iteration_start;
        if elapsed < MIN_ITERATION_SECONDS  sleep_milliseconds(xx ((MIN_ITERATION_SECONDS - elapsed) * 1000));
    }
}

#scope_file

#if OS == .MACOS {
    #import "Objective_C";
    #import "Objective_C/AppKit";
}

had_focus : bool;

// The screen rectangle in the window, from the last present.
view_x     : float;
view_y     : float;
view_scale : float = 1;

native_key :: (code : Key_Code) -> Key {
    if code == {
        case .SHIFT;                return .SHIFT;
        case .CTRL;                 return .CTRL;
        case .ALT;                  return .ALT;
        case .MOUSE_BUTTON_LEFT;    return .MOUSE_LEFT;
        case .MOUSE_BUTTON_MIDDLE;  return .MOUSE_MIDDLE;
        case .MOUSE_BUTTON_RIGHT;   return .MOUSE_RIGHT;
        case .F1;                   return .F1;
        case .F2;                   return .F2;
        case .F3;                   return .F3;
        case .F4;                   return .F4;
    }
    // Up to the arrows, Key has the same values as Key_Code.
    if code <= .ARROW_RIGHT  return cast(Key) code;
    return 0;
}

// Simp.swap_buffers ignores its vsync argument and never sets a swap interval.
enable_vsync :: () {
    #if OS == .MACOS {
        interval : s32 = 1;
        NSOpenGLContext.setValues(NSOpenGLContext.currentContext(), *interval, NSOpenGLContextParameterSwapInterval);
    } else #if OS == .WINDOWS {
        if GL.wglSwapIntervalEXT  GL.wglSwapIntervalEXT(1);
    } else {
        // @Incomplete: Linux needs glXSwapIntervalEXT with the display and the drawable. The sleep guard paces it for now.
    }
}

present :: () {
    bitmap : Simp.Bitmap;
    bitmap.width      = screen.width;
    bitmap.height     = screen.height;
    bitmap.data.data  = cast(*u8) screen.pixels.data;
    bitmap.data.count = screen.pixels.count * 4;
    bitmap.stride     = screen.width * 4;
    bitmap.format     = .RGBA8;

    first_upload := screen_texture.gl_handle == 0;
    Simp.texture_load_from_bitmap(*screen_texture, *bitmap);

    if first_upload {
        // @Robustness: Simp makes GL_LINEAR textures and does not set the filter again on upload.
        GL.glBindTexture(GL.GL_TEXTURE_2D, screen_texture.gl_handle);
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST);
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_NEAREST);
    }

    window_width, window_height := Simp.get_render_dimensions(window);

    // Sharp bilinear: integer prescale with nearest, then the rest with linear.
    fit := min(window_width / cast(float) WIDTH, window_height / cast(float) HEIGHT);
    n   := cast(s32) max(1.0, floor(fit));
    if fit >= xx n && fit < n * 1.01  fit = xx n; // Snap: a linear step this small only blurs.

    if prescale_texture.width != WIDTH * n || prescale_texture.height != HEIGHT * n || !prescale_texture.gl_handle {
        if prescale_texture.gl_handle  Simp.texture_destroy(*prescale_texture);
        prescale_texture = Simp.texture_create_render_target(WIDTH * n, HEIGHT * n, .RGBA8);
        GL.glBindTexture(GL.GL_TEXTURE_2D, prescale_texture.gl_handle);
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_LINEAR);
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_LINEAR);
    }

    pw := cast(float) prescale_texture.width;
    ph := cast(float) prescale_texture.height;
    Simp.set_render_target(*prescale_texture, .LEFT_HANDED);
    Simp.set_shader_for_images(*screen_texture);
    Simp.immediate_quad(.{0, 0}, .{pw, 0}, .{pw, ph}, .{0, ph});

    Simp.set_render_target(window, .LEFT_HANDED);
    Simp.clear_render_target(0, 0, 0, 1);

    w := round(WIDTH  * fit);
    h := round(HEIGHT * fit);
    x := floor((window_width  - w) / 2);
    y := floor((window_height - h) / 2);

    view_x     = x;
    view_y     = y;
    view_scale = fit;

    Simp.set_shader_for_images(*prescale_texture);
    Simp.immediate_quad(.{x, y}, .{x + w, y}, .{x + w, y + h}, .{x, y + h});

    Simp.swap_buffers(window);
}

round :: (f : float) -> float {
    return floor(f + 0.5);
}
