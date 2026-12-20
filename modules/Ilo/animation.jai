#import "Hash_Table";

#scope_export

Frame :: struct {
    x, y, width, height : s32; // In the sheet image, in pixels.
    duration_ms         : s32;
}

Animation :: struct {
    name : string;
    frame : []Frame;
}

Spritesheet :: struct {
    image : Image;
    // Baked by ilovox, with the same layout as image. Empty in other sheets. The ilovox README has the encodings.
    normal, depth, material, ao : Image;
    animations : Table(string, Animation);
}

#scope_file

Animation_Atlas :: struct {
    sheets : Table(string, Spritesheet);
}

g_animation_atlas : Animation_Atlas; 


#scope_export

load_animation_atlas_from_pack :: () {
    package : Simple_Package.Load_Package;
    if !pack || !Simple_Package.init_from_memory(*package, pack, "data.pack") {
        log_error("Ilo: no pack to load animations from.\n");
        return;
    }

    for package.entries {
        if !ends_with(it.name, ".anim")  continue;
        name := path_strip_extension(it.name);

        sheet : Spritesheet;
        image, image_ok := load_qoi(tprint("%.qoi", name));
        if !image_ok {
            log_error("Ilo: no sheet image for '%'.\n", name);
            continue;
        }
        sheet.image = image;

        sheet.normal   = load_qoi(tprint("%.normal.qoi",   name), .RGBA8_RAW);
        sheet.depth    = load_qoi(tprint("%.depth.qoi",    name), .DEPTH);
        sheet.material = load_qoi(tprint("%.material.qoi", name), .RGBA8_RAW);
        sheet.ao       = load_qoi(tprint("%.ao.qoi",       name));

        if !read_animations(*sheet, it.data) {
            log_error("Ilo: '%' is not a version 1 .anim file.\n", it.name);
            continue;
        }
        table_set(*g_animation_atlas.sheets, name, sheet);
    }
}


Animation_Handle :: struct {
    valid     : bool = false;
    animation : *Animation;
    sheet     : *Spritesheet;
}

get_animation_handle :: (query : string) -> Animation_Handle {
    sheet_name, animation_name := parse_animation_query(query);
    sheet := table_find_pointer(*g_animation_atlas.sheets, sheet_name);
    if !sheet {
        log_error("Ilo: no sheet '%'.\n", sheet_name);
        return .{};
    }
    animation := table_find_pointer(*sheet.animations, animation_name);
    if !animation {
        log_error("Ilo: no animation '%' in sheet '%'.\n", animation_name, sheet_name);
        return .{};
    }
    return .{
        true,
        animation,
        sheet,
    };
}

draw_animation_frame :: (handle : Animation_Handle, frame : s32, position: Vector3, camera : *Camera) {
    if frame < 0 || frame >= handle.animation.frame.count {
        log_error("Ilo: '%' has no frame %, only %.\n", handle.animation.name, frame, handle.animation.frame.count);
        return;
    }
    draw_sprite(handle.animation.frame[frame], position, camera, handle.sheet);
}

Blend_Mode :: enum {
    ALPHA;
}

#scope_file

parse_animation_query :: (query : string) -> (string, string) {
    found, sheet, animation := split_from_left(query, #char ".");
    if !found {
        print("Ilo: malformed animation query (%)\n", query);
        return query, "";
    }
    return sheet, animation;
}

draw_sprite :: (
    frame         : Frame,
    position      : Vector3,
    camera        : *Camera,
    sheet         : *Spritesheet,
    blend_mode    : Blend_Mode = .ALPHA
) {
    if sheet.normal.valid == false {
        print("Sheet normal is null.... \n");
        return;
    }

    src_normal  := *sheet.normal;
    src_depth   := *sheet.depth;
    src_albedo  := *sheet.image;

    dest_albedo := *g_render_buffers.albedo;
    dest_normal := *g_render_buffers.normal;
    dest_depth  := *g_render_buffers.depth; 

    x, y := world_to_screen(camera, position);
    x -= frame.width / 2;
    y -= frame.height / 2;
    x += (dest_albedo.width  - WIDTH)  / 2;
    y += (dest_albedo.height - HEIGHT) / 2;

    x0 := max(x, 0);
    y0 := max(y, 0);
    x1 := min(x + frame.width,  dest_albedo.width);
    y1 := min(y + frame.height, dest_albedo.height);

    if x0 >= x1 || y0 >= y1 return;

    basedepth := cast,no_check(u32)world_to_depth_offset(position) + DEPTH_BIAS;

    for py : y0..y1-1 {
        // albedo is the same size as the others and is the only
        // one we're guaranteed to have so let's use it's size.
        src_start := (frame.y + py - y) * src_albedo.width + frame.x;
        dest_start := py * dest_albedo.width;
        
        for px : x0..x1-1 {
            s := src_start + px - x;
            d := dest_start + px;
            
            albedo := src_albedo.pixels[s];
            _, _, _, a := to_rgba(albedo);
            if a <= 0 then continue;
            
            if src_depth.valid {    
                depth := basedepth + src_depth.pixels[s];
                if depth <= dest_depth.pixels[d] then continue;
                dest_depth.pixels[d] = depth;
            }

            dest_albedo.pixels[d] = src_albedo.pixels[s];
            if src_normal.valid {
                dest_normal.pixels[d] = src_normal.pixels[s];
            }
        }
    }
}

blend :: inline (source : u32, destination : u32) -> u32 {
    alpha := source >> 24;
    if alpha == 255  return source;
    if alpha == 0    return destination;

    result : u32;
    for shift : u32.[0, 8, 16, 24] {
        s := (source      >> shift) & 0xFF;
        d := (destination >> shift) & 0xFF;
        result |= (s + (d * (255 - alpha) + 127) / 255) << shift;
    }
    return result;
}

load_qoi :: (name : string, format : Pixel_Format = .RGBA8_PREMULTIPLIED) -> Image, bool {
    data, found := pack_file(name);
    if !found  return .{}, false;

    ok, bytes, desc := Qoi.QOIDecode(data);
    if !ok  return .{}, false;
    defer array_free(bytes);

    image := make_image(desc.width, desc.height);
    for * image.pixels {
        p := bytes.data + it_index * desc.channels;
        a := ifx desc.channels == 4 then p[3] else 255;
        if format == {
            case .RGBA8_PREMULTIPLIED;
                it.* = rgba8_premultiplied(p[0], p[1], p[2], a);
            case .RGBA8_RAW;
                r32, g32, b32, a32 : u32 = p[0], p[1], p[2], a;
                it.* = r32 | (g32 << 8) | (b32 << 16) | (a32 << 24);
            case .DEPTH;
                r32, g32, b32, a32 : u32 = p[0], p[1], p[2], a;
                it.* = r32*256 + g32 - 32768;
        }
    }
    image.format = format;
    return image, true;
}

// The layout is described in aseprite_build.jai. Names point into data.
read_animations :: (sheet : *Spritesheet, data : [] u8) -> bool {
    rest := cast(string) data;
    if rest.count < 8 || read_string(*rest, 4) != "ILOA" || read_s32(*rest) != 1  return false;

    all_frames := NewArray(read_s32(*rest), Frame);
    defer array_free(all_frames);
    for * all_frames {
        it.x           = read_s32(*rest);
        it.y           = read_s32(*rest);
        it.width       = read_s32(*rest);
        it.height      = read_s32(*rest);
        it.duration_ms = read_s32(*rest);
    }

    animation_count := read_s32(*rest);
    for 1..animation_count {
        animation : Animation;
        animation.name  = read_string(*rest, read_s32(*rest));
        animation.frame = NewArray(read_s32(*rest), Frame);
        for * animation.frame  it.* = all_frames[read_s32(*rest)];
        table_set(*sheet.animations, animation.name, animation);
    }
    return true;
}

read_string :: (rest : *string, count : s64) -> string {
    assert(count >= 0 && count <= rest.count, "Truncated .anim data.");
    result := string.{count, rest.data};
    rest.data  += count;
    rest.count -= count;
    return result;
}

read_s32 :: (rest : *string) -> s32 {
    value : s32;
    memcpy(*value, read_string(rest, 4).data, 4);
    return value;
}

#import "Basic";
#import "Math";
#import "String";
Simple_Package :: #import,file "modules/Simple_Package.jai";
