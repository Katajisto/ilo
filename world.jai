Block_Type :: struct {
    name : string;
    variants : []string;
    runtime_variants : []Animation_Handle;
    size : Vector3; 
}

Block_Placement :: struct {
    type : u16;
    variant : u8;
    x, y, z : s32;
}

World :: struct {
    name : string;
    types : [..]string;
    blocks : [..]Block_Placement;
    sprites : [..][4]Animation_Handle; @JsonIgnore
}

Worlds :: struct {
    worlds : [..] *World;
}

g_worlds : Worlds;
g_world_hashes : Table(string, u64);

WORLDS_FOLDER    :: "worlds";
WORLD_EXTENSION  :: ".world";

load_worlds_from_pack :: () {
    for package.entries {
        if !begins_with(it.name, WORLDS_FOLDER) || !ends_with(it.name, WORLD_EXTENSION)  continue;

        name := path_strip_extension(path_filename(it.name));
        hash := hash_bytes(it.data);
        existing := find_world(name);
        known := table_find_pointer(*g_world_hashes, name);
        if existing && known && known.* == hash  continue;

        ok, parsed := Jaison.json_parse_string(cast(string) it.data, World);
        if !ok {
            log_error("Ilo: cannot read world '%'.\n", it.name);
            continue;
        }

        if existing {
            array_free(existing.blocks);
            existing.blocks = parsed.blocks;
            for existing.types  free(it);
            array_free(existing.types);
            existing.types = parsed.types;
        } else {
            existing = New(World);
            existing.* = parsed;
            existing.name = copy_string(name);
            array_add(*g_worlds.worlds, existing);
        }
        table_set(*g_world_hashes, existing.name, hash);
    }

    // Every world, since a sheet may have changed even if the world did not.
    for g_worlds.worlds  find_world_sprites(it);
}

find_world_sprites :: (world : *World) {
    array_resize(*world.sprites, world.types.count);
    for type, i : world.types {
        for r : 0..3  world.sprites[i][r] = get_animation_handle(tprint("%/r%", type, r));
    }
}

// Each block's sprite on its cell, frame 0. The depth buffer sorts them out.
draw_world :: (world : *World, camera : *Camera) {
    for world.blocks {
        if it.type >= world.sprites.count  continue;
        handle := world.sprites[it.type][it.variant % 4];
        if !handle.valid || !handle.animation.frame.count  continue;
        draw_animation_frame(handle, 0, .{cast(float) it.x, cast(float) it.y, cast(float) it.z}, camera);
    }
}

find_world :: (name : string) -> *World {
    for g_worlds.worlds  if it.name == name  return it;
    return null;
}

add_world :: (name : string) -> *World {
    existing := find_world(name);
    if existing  return existing;
    world := New(World);
    world.name = copy_string(name);
    array_add(*g_worlds.worlds, world);
    return world;
}

#if OS != .WASM {
    save_world :: (world : *World) -> bool {
        folder := tprint("%/%", ASSETS_PATH, WORLDS_FOLDER);
        make_directory_if_it_does_not_exist(folder, recursive = true);

        path := tprint("%/%%", folder, world.name, WORLD_EXTENSION);
        json := Jaison.json_write_string(world.*);
        defer free(json);

        if !write_entire_file(path, json) {
            log_error("Ilo: cannot save world '%' to '%'.\n", world.name, path);
            return false;
        }
        return true;
    }

    save_all_worlds :: () -> bool {
        ok := true;
        for g_worlds.worlds  if !save_world(it)  ok = false;
        return ok;
    }

    ASSETS_PATH :: #run tprint("%../../assets", #filepath);

    #import "File";
}

#scope_file

Jaison         :: #import,dir  "modules/Jaison";
Simple_Package :: #import,file "modules/Simple_Package.jai";
#import "String";
#import "Hash_Table";
