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

// Sheets and animations are allocated one by one and never move, so an Animation_Handle stays good
// when the pack is reloaded: the sheet is filled in again in the same place.
Spritesheet :: struct {
    name  : string;
    image : Image;
    // Baked by the editor, with the same layout as image. Empty in other sheets.
    normal, depth, material, ao : Image;
    animations : Table(string, *Animation);  // The keys are the animations' own names.
    source_hash : u64;  // Of the pack entries it was made from, to tell on a reload if they changed.
}

#scope_file

Animation_Atlas :: struct {
    sheets : Table(string, *Spritesheet);  // The keys are the sheets' own names.
}

g_animation_atlas : Animation_Atlas; 


#scope_export

// Makes the atlas match the pack. Called at start and after each reload. A sheet whose entries did not
// change is left alone, a changed one is decoded again into the same Spritesheet, and a sheet that is
// no longer in the pack is emptied, so that nothing draws stale pictures.
load_animation_atlas_from_pack :: () {
    seen : [..] string;
    seen.allocator = temp;

    for package.entries {
        if !ends_with(it.name, ".anim")  continue;
        name := path_strip_extension(it.name);
        array_add(*seen, name);

        hash := sheet_source_hash(name);
        existing_slot := table_find_pointer(*g_animation_atlas.sheets, name);
        if existing_slot && existing_slot.*.source_hash == hash  continue;

        fresh : Spritesheet;
        image, image_ok := load_qoi(tprint("%.qoi", name));
        if !image_ok {
            log_error("Ilo: no sheet image for '%'.\n", name);
            continue;
        }
        fresh.image = image;

        fresh.normal   = load_qoi(tprint("%.normal.qoi",   name), .RGBA8_RAW);
        fresh.depth    = load_qoi(tprint("%.depth.qoi",    name), .DEPTH);
        fresh.material = load_qoi(tprint("%.material.qoi", name), .RGBA8_RAW);
        fresh.ao       = load_qoi(tprint("%.ao.qoi",       name));
        fresh.source_hash = hash;

        if !read_animations(*fresh, it.data) {
            log_error("Ilo: '%' is not a version 1 .anim file.\n", it.name);
            free_images(*fresh);
            continue;
        }

        if existing_slot {
            replace_sheet(existing_slot.*, *fresh);
        } else {
            sheet := New(Spritesheet);
            sheet.* = fresh;
            sheet.name = copy_string(name);
            table_set(*g_animation_atlas.sheets, sheet.name, sheet);
        }
    }

    for sheet : g_animation_atlas.sheets {
        found := false;
        for seen  if it == sheet.name  found = true;
        if !found  clear_sheet(sheet);
    }
}

Animation_Handle :: struct {
    valid     : bool = false;
    animation : *Animation;
    sheet     : *Spritesheet;
}

get_animation_handle :: (query : string) -> Animation_Handle {
    sheet_name, animation_name := parse_animation_query(query);
    sheet_slot := table_find_pointer(*g_animation_atlas.sheets, sheet_name);
    if !sheet_slot {
        log_error("Ilo: no sheet '%'.\n", sheet_name);
        return .{};
    }
    animation_slot := table_find_pointer(*sheet_slot.*.animations, animation_name);
    if !animation_slot {
        log_error("Ilo: no animation '%' in sheet '%'.\n", animation_name, sheet_name);
        return .{};
    }
    return .{
        true,
        animation_slot.*,
        sheet_slot.*,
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

// The .anim layout: "ILOA", version 1, then frames and animations, all s32. The editor writes it.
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
        animation := New(Animation);
        animation.name  = copy_string(read_string(*rest, read_s32(*rest)));
        animation.frame = NewArray(read_s32(*rest), Frame);
        for * animation.frame  it.* = all_frames[read_s32(*rest)];
        table_set(*sheet.animations, animation.name, animation);
    }
    return true;
}

free_images :: (sheet : *Spritesheet) {
    array_free(sheet.image.pixels);
    array_free(sheet.normal.pixels);
    array_free(sheet.depth.pixels);
    array_free(sheet.material.pixels);
    array_free(sheet.ao.pixels);
    sheet.image    = .{};
    sheet.normal   = .{};
    sheet.depth    = .{};
    sheet.material = .{};
    sheet.ao       = .{};
}

// Empties a sheet that is not in the pack any more. Its animations stay, with no frames.
clear_sheet :: (sheet : *Spritesheet) {
    free_images(sheet);
    for animation : sheet.animations {
        array_free(animation.frame);
        animation.frame = .[];
    }
    sheet.source_hash = 0;
}

// Puts what was loaded into an existing sheet, so that every handle to it and to its animations stays good.
// An animation that is gone keeps its place with no frames. fresh is used up.
replace_sheet :: (sheet : *Spritesheet, fresh : *Spritesheet) {
    free_images(sheet);
    sheet.image    = fresh.image;
    sheet.normal   = fresh.normal;
    sheet.depth    = fresh.depth;
    sheet.material = fresh.material;
    sheet.ao       = fresh.ao;
    sheet.source_hash = fresh.source_hash;

    for animation : sheet.animations {
        array_free(animation.frame);
        animation.frame = .[];
    }
    for animation : fresh.animations {
        slot := table_find_pointer(*sheet.animations, animation.name);
        if slot {
            slot.*.frame = animation.frame;
            free(animation.name);
            free(animation);
        } else {
            table_set(*sheet.animations, animation.name, animation);
        }
    }
    deinit(*fresh.animations);
}

// A number for the pack entries a sheet is made of, which changes if any of them does.
sheet_source_hash :: (name : string) -> u64 {
    hash := FNV_SEED;
    for suffix : string.[".anim", ".qoi", ".normal.qoi", ".depth.qoi", ".material.qoi", ".ao.qoi"] {
        data, found := pack_file(tprint("%%", name, suffix));
        hash = hash_bytes(data, hash ^ cast(u64) (ifx found then 1 else 0));
    }
    return hash;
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
