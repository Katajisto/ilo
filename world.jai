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
    blocks : [..]Block_Placement;
}

Worlds :: struct {
    worlds : [..] World;
}

g_worlds : Worlds;

WORLDS_FOLDER    :: "worlds";
WORLD_EXTENSION  :: ".world";

load_worlds_from_pack :: () {
    package : Simple_Package.Load_Package;
    if !pack || !Simple_Package.init_from_memory(*package, pack, "data.pack") {
        log_error("Ilo: no pack to load worlds from.\n");
        return;
    }

    for package.entries {
        if !begins_with(it.name, WORLDS_FOLDER) || !ends_with(it.name, WORLD_EXTENSION)  continue;

        ok, world := Jaison.json_parse_string(cast(string) it.data, World);
        if !ok {
            log_error("Ilo: cannot read world '%'.\n", it.name);
            continue;
        }
        world.name = copy_string(path_strip_extension(path_filename(it.name)));
        array_add(*g_worlds.worlds, world);
    }
}

find_world :: (name : string) -> *World {
    for * g_worlds.worlds  if it.name == name  return it;
    return null;
}

add_world :: (name : string) -> *World {
    existing := find_world(name);
    if existing  return existing;
    world := array_add(*g_worlds.worlds);
    world.name = copy_string(name);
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
        for * g_worlds.worlds  if !save_world(it)  ok = false;
        return ok;
    }

    ASSETS_PATH :: #run tprint("%../../assets", #filepath);

    #import "File";
}

#scope_file

Jaison         :: #import,dir  "modules/Jaison";
Simple_Package :: #import,file "modules/Simple_Package.jai";
#import "String";
