#scope_module

impl_pack_path :: () -> string {
    if PACK_PATH.count  return PACK_PATH;
    return tprint("%data.pack", path_strip_filename(get_path_of_running_executable()));
}

// A number that changes when the pack file does, or 0 if there is none. Both the time and the size
// count, because a quick rewrite may keep the time.
impl_pack_stamp :: () -> u64 {
    modtime, size, ok := file_modtime_and_size(impl_pack_path());
    if !ok  return 0;
    micros : u64 = xx,no_check to_microseconds(modtime);
    return micros ^ ((cast(u64) size) * 0x9E3779B97F4A7C15);
}

impl_load_pack :: () -> [] u8 {
    path := impl_pack_path();
    data, ok := read_entire_file(path, log_errors = false);
    if !ok {
        log_error("Ilo: cannot read the pack '%'.\n", path);
        return .[];
    }
    return xx data;
}

#scope_file

#import "Basic";
#import "String";
#import "File";
#import "System";
#import "File_Utilities";
