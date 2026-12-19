// For the metaprogram only: pack_build.jai loads this.
//
// Each Aseprite file in the assets folder becomes two pack entries:
//     sprites/player.aseprite -> sprites/player.qoi   the sheet, straight RGBA
//                                sprites/player.anim  frames and animations, see animation.jai
//
// Files baked by ilovox also get a sheet for each baked map, with the frames in the same places:
//     tiles.aseprite -> tiles.normal.qoi, tiles.depth.qoi, tiles.material.qoi, tiles.ao.qoi
// The main sheet only has the visible layers, so there it is the touch-ups over the albedo.
//
// Aseprite's CLI exports a PNG sheet and a JSON file into a scratch folder. They are
// converted from there, and the scratch folder is deleted afterwards whatever happens.

is_aseprite_source :: (name : string) -> bool {
    return ends_with(name, ".aseprite") || ends_with(name, ".ase");
}

Aseprite_Source :: struct {
    path       : string; // On disk.
    entry_stem : string; // Pack entry name without the extension, for example "sprites/player".
}

// Adds the .qoi and .anim entries of every source to package. Returns false after reporting the problem.
add_aseprite_entries :: (package : *Simple_Package.Create_Package, sources : [] Aseprite_Source, scratch_path : string) -> bool {
    if !sources  return true;

    aseprite, found := find_aseprite_binary();
    if !found {
        log_error("% Aseprite file(s) to export, but no aseprite was found. Looked at $ASEPRITE, $HOME/bin/aseprite and PATH.", sources.count);
        return false;
    }

    if is_directory(scratch_path)  delete_directory(scratch_path);
    if !make_directory_if_it_does_not_exist(scratch_path, recursive = true) {
        log_error("Cannot make the scratch folder '%'.", scratch_path);
        return false;
    }
    defer delete_directory(scratch_path);

    for sources {
        // Numbered so nested sources don't need nested scratch folders.
        png_path  := tprint("%/%.png",  scratch_path, it_index);
        json_path := tprint("%/%.json", scratch_path, it_index);

        result, output, error := run_command(aseprite, "-b", it.path,
            "--sheet", png_path, "--data", json_path,
            "--format", "json-array", "--list-tags",
            capture_and_return_output = true);
        if result.type != .EXITED || result.exit_code != 0 {
            log_error("Aseprite cannot export '%'.\n%\n%", it.path, output, error);
            return false;
        }

        qoi, qoi_ok := png_to_qoi(png_path);
        if !qoi_ok {
            log_error("Cannot convert the sheet of '%' to QOI.", it.path);
            return false;
        }

        anim, anim_ok := aseprite_json_to_anim(json_path);
        if !anim_ok {
            log_error("Cannot read the frames and tags of '%'.", it.path);
            return false;
        }

        Simple_Package.add(package, tprint("%.qoi",  it.entry_stem), qoi);
        Simple_Package.add(package, tprint("%.anim", it.entry_stem), anim);

        if !add_baked_maps(package, aseprite, it, tprint("%/%", scratch_path, it_index))  return false;
    }

    print("Aseprite: exported % sheet(s).\n", sources.count);
    return true;
}

#scope_file

find_aseprite_binary :: () -> path : string, found : bool {
    candidates : [..] string;
    candidates.allocator = temp;

    #if OS == .LINUX || OS == .MACOS {
        POSIX :: #import "POSIX";
        read_env :: (name : string) -> string {
            value := POSIX.getenv(temp_c_string(name));
            if !value  return "";
            return to_string(value);
        }

        override := read_env("ASEPRITE");
        if override  array_add(*candidates, override);

        home := read_env("HOME");
        if home  array_add(*candidates, tprint("%/bin/aseprite", home));
    }
    #if OS == .MACOS {
        array_add(*candidates, "/Applications/Aseprite.app/Contents/MacOS/aseprite");
    }
    array_add(*candidates, "aseprite");

    for candidates {
        // Running it also rules out a path that exists but cannot run.
        result := run_command(it, "--version", capture_and_return_output = true);
        if result.type == .EXITED && result.exit_code == 0  return it, true;
    }
    return "", false;
}

BAKED_MAPS :: string.["normal", "depth", "material", "ao"];

add_baked_maps :: (package : *Simple_Package.Create_Package, aseprite : string, source : Aseprite_Source, scratch_stem : string) -> bool {
    // The baked layers are hidden, and only --all-layers lists those.
    json_path := tprint("%_layers.json", scratch_stem);
    result, output, error := run_command(aseprite, "-b", "--all-layers", "--list-layers", source.path,
        "--sheet", tprint("%_layers.png", scratch_stem), "--data", json_path,
        "--format", "json-array",
        capture_and_return_output = true);
    if result.type != .EXITED || result.exit_code != 0 {
        log_error("Aseprite cannot list the layers of '%'.\n%\n%", source.path, output, error);
        return false;
    }

    text, read_ok := read_entire_file(json_path);
    if !read_ok {
        log_error("Cannot read the layers of '%'.", source.path);
        return false;
    }
    parse_ok, sheet := Jaison.json_parse_string(text, Json_Sheet);
    if !parse_ok {
        log_error("Cannot read the layers of '%'.", source.path);
        return false;
    }

    for map : BAKED_MAPS {
        // Found by ilovox's marker, because the layer can be renamed in Aseprite.
        // The marker can carry more after a ':', for example "ilovox:baked:normal:32x48".
        marker := tprint("ilovox:baked:%", map);
        layer_name : string;
        for sheet.meta.layers {
            if !begins_with(it.data, marker)  continue;
            if it.data.count == marker.count || it.data[marker.count] == #char ":"  layer_name = it.name;
        }
        if !layer_name  continue;

        // --layer takes a name, and would merge layers that share it.
        same_name := 0;
        for sheet.meta.layers  if it.name == layer_name  same_name += 1;
        if same_name > 1 {
            log_error("'%' has % layers called '%'. Rename the others, so the baked one can be exported.", source.path, same_name, layer_name);
            return false;
        }

        png_path := tprint("%_%.png", scratch_stem, map);
        result, output, error := run_command(aseprite, "-b", "--layer", layer_name, source.path,
            "--sheet", png_path, "--data", tprint("%_%.json", scratch_stem, map),
            "--format", "json-array",
            capture_and_return_output = true);
        if result.type != .EXITED || result.exit_code != 0 {
            log_error("Aseprite cannot export the layer '%' of '%'.\n%\n%", layer_name, source.path, output, error);
            return false;
        }

        qoi, qoi_ok := png_to_qoi(png_path);
        if !qoi_ok {
            log_error("Cannot convert the layer '%' of '%' to QOI.", layer_name, source.path);
            return false;
        }
        Simple_Package.add(package, tprint("%.%.qoi", source.entry_stem, map), qoi);
    }
    return true;
}

png_to_qoi :: (path : string) -> [] u8, bool {
    width, height, channels : s32;
    pixels := stbi_load(temp_c_string(path), *width, *height, *channels, 4);
    if !pixels  return .[], false;
    defer stbi_image_free(pixels);

    rgba : [] u8;
    rgba.data  = pixels;
    rgba.count = width * height * 4;
    ok, qoi := Qoi.QOIEncode(.{width = width, height = height, channels = 4}, rgba);
    return qoi, ok;
}

// The parts of Aseprite's --format json-array output that are used.
Json_Rect  :: struct { x, y, w, h : s32; }
Json_Frame :: struct { frame : Json_Rect; duration : s32; }
Json_Tag   :: struct { name : string; from, to : s32; direction : string; }
Json_Layer :: struct { name : string; data : string; }
Json_Meta  :: struct { frameTags : [] Json_Tag; layers : [] Json_Layer; }
Json_Sheet :: struct { frames : [] Json_Frame; meta : Json_Meta; }

// The .anim layout, all numbers s32 little-endian. animation.jai reads it.
//     "ILOA" version
//     frame_count       then per frame: x y w h duration_ms
//     animation_count   then per animation: name_count name_bytes step_count steps (frame indices)
//
// Steps spell out the tag's direction, so the runtime only ever plays steps forward:
// from 1 to 4, pingpong gives the steps 1 2 3 4 3 2.
ANIM_VERSION :: 1;

aseprite_json_to_anim :: (path : string) -> [] u8, bool {
    text, read_ok := read_entire_file(path);
    if !read_ok  return .[], false;
    parse_ok, sheet := Jaison.json_parse_string(text, Json_Sheet);
    if !parse_ok || !sheet.frames  return .[], false;

    builder : String_Builder;
    append(*builder, "ILOA");
    put(*builder, ANIM_VERSION);

    put(*builder, sheet.frames.count);
    for sheet.frames {
        put(*builder, it.frame.x);
        put(*builder, it.frame.y);
        put(*builder, it.frame.w);
        put(*builder, it.frame.h);
        put(*builder, it.duration);
    }

    tags := sheet.meta.frameTags;
    if !tags {
        // No tags: one animation over every frame, named after nothing.
        everything := Json_Tag.{name = "", from = 0, to = xx (sheet.frames.count - 1), direction = "forward"};
        tags = .[everything];
    }

    put(*builder, tags.count);
    for tags {
        if it.from < 0 || it.to >= sheet.frames.count || it.from > it.to  return .[], false;

        put(*builder, it.name.count);
        append(*builder, it.name);

        steps : [..] s32;
        steps.allocator = temp;
        if it.direction == {
            case "reverse";
                for < frame : it.to..it.from  array_add(*steps, frame);
            case "pingpong";
                for frame : it.from..it.to     array_add(*steps, frame);
                for < frame : it.to-1..it.from+1  array_add(*steps, frame);
            case "pingpong_reverse";
                for < frame : it.to..it.from   array_add(*steps, frame);
                for frame : it.from+1..it.to-1  array_add(*steps, frame);
            case;
                for frame : it.from..it.to     array_add(*steps, frame);
        }

        put(*builder, steps.count);
        for steps  put(*builder, it);
    }

    return cast([] u8) builder_to_string(*builder), true;
}

put :: (builder : *String_Builder, value : s64) {
    v : s32 = xx value;
    append(builder, cast(*u8) *v, size_of(s32));
}

#import "Basic";
#import "String";
#import "File";
#import "File_Utilities";
#import "Process";
#import "stb_image";
Jaison         :: #import,dir  "modules/Jaison";
Qoi            :: #import,file "modules/Qoi.jai";
Simple_Package :: #import,file "modules/Simple_Package.jai";
