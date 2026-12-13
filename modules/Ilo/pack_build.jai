// For the metaprogram only.

// Entry names are relative to assets_path, for example "sprites/player.qoi". Files that start with '.' are skipped.
make_pack :: (assets_path : string, pack_path : string) -> bool {
    Visit :: struct {
        package      : Simple_Package.Create_Package;
        prefix_count : s64;
        ok           := true;
    }
    visit : Visit;
    visit.prefix_count = assets_path.count + 1;

    visitor :: (info : *File_Visit_Info, visit : *Visit) {
        if begins_with(info.short_name, ".")  return;
        data, ok := read_entire_file(info.full_name);
        if !ok {
            visit.ok = false;
            return;
        }
        name := slice(info.full_name, visit.prefix_count, info.full_name.count - visit.prefix_count);
        Simple_Package.add(*visit.package, name, cast([] u8) data);
    }

    if !visit_files(assets_path, true, *visit, visitor)  return false;
    if !visit.ok  return false;
    return Simple_Package.write(*visit.package, pack_path);
}

#scope_file

#import "Basic";
#import "String";
#import "File";
#import "File_Utilities";
Simple_Package :: #import,file "modules/Simple_Package.jai";
