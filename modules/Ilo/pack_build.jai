// For the metaprogram only.

// Entry names are relative to assets_path, for example "sprites/player.qoi". Files that start with '.' are skipped.
// Aseprite files are not packed themselves: see aseprite_build.jai for what goes in instead.
make_pack :: (assets_path : string, pack_path : string) -> bool {
    Visit :: struct {
        package      : Simple_Package.Create_Package;
        prefix_count : s64;
        aseprites    : [..] Aseprite_Source;
        ok           := true;
    }
    visit : Visit;
    visit.prefix_count = assets_path.count + 1;

    visitor :: (info : *File_Visit_Info, visit : *Visit) {
        if begins_with(info.short_name, ".")  return;
        name := slice(info.full_name, visit.prefix_count, info.full_name.count - visit.prefix_count);
        if is_aseprite_source(info.short_name) {
            stem := copy_string(path_strip_extension(name));
            array_add(*visit.aseprites, .{path = copy_string(info.full_name), entry_stem = stem});
            return;
        }
        data, ok := read_entire_file(info.full_name);
        if !ok {
            visit.ok = false;
            return;
        }
        Simple_Package.add(*visit.package, name, cast([] u8) data);
    }

    if !visit_files(assets_path, true, *visit, visitor)  return false;
    if !visit.ok  return false;

    // Next to the assets folder, for example ilo/.build/aseprite.
    scratch_path := tprint("%.build/aseprite", path_strip_filename(assets_path));
    if !add_aseprite_entries(*visit.package, visit.aseprites, scratch_path)  return false;

    return Simple_Package.write(*visit.package, pack_path);
}

#load "aseprite_build.jai";

#scope_file

#import "Basic";
#import "String";
#import "File";
#import "File_Utilities";
Simple_Package :: #import,file "modules/Simple_Package.jai";
