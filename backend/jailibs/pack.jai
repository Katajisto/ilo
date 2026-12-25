#scope_module

impl_load_pack :: () -> [] u8 {
    path := tprint("%data.pack", path_strip_filename(get_path_of_running_executable()));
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
