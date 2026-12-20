// jai first.jai                    builds/<cpu>-debug, for example builds/arm64-debug
// jai first.jai - release          builds/<cpu>-release
// jai first.jai - wasm             builds/web-debug
// jai first.jai - wasm release     builds/web-release
// jai first.jai - release iprof    iprof profiler, only native builds

#run,stallable {
    set_build_options_dc(.{do_output = false});

    target_is_wasm := false;
    is_release     := false;
    use_iprof      := false;
    for get_build_options().compile_time_command_line {
        if it == "wasm" {
            target_is_wasm = true;
        } else if it == "release" {
            is_release = true;
        } else if it == "iprof" {
            use_iprof = true;
        } else {
            compiler_report(tprint("Unknown argument '%'. Use 'wasm', 'release', 'iprof' or a mix.", it));
            return;
        }
    }

    if use_iprof && target_is_wasm {
        compiler_report("Iprof only works in native builds.");
        return;
    }

    w := compiler_create_workspace(ifx target_is_wasm then "Wasm" else "Native");
    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);

    target_name := "web";
    if !target_is_wasm {
        if options.cpu_target == {
            case .X64;   target_name = "x86";
            case .ARM64; target_name = "arm64";
            case;
                compiler_report(tprint("Unknown CPU '%'.", options.cpu_target));
                return;
        }
    }
    output_path := tprint("%builds/%-%/", #filepath, target_name, ifx is_release then "release" else "debug");
    make_directory_if_it_does_not_exist(output_path, recursive = true);

    assets_path := tprint("%assets", #filepath);
    pack_path   := tprint("%data.pack", output_path);
    if is_directory(assets_path) {
        if !make_pack(assets_path, pack_path) {
            compiler_report("Cannot make data.pack from the assets folder.");
            return;
        }
    } else {
        if file_exists(pack_path)  file_delete(pack_path);
        print("No assets folder: the build has no data.pack.\n");
    }

    import_paths : [..] string;
    array_add(*import_paths, tprint("%modules/Ilo/modules", #filepath));

    options.output_path = output_path;
    if is_release  set_optimization(*options, .OPTIMIZED);

    if target_is_wasm {
        options.output_type                         = .EXECUTABLE;
        options.backend                             = .LLVM;
        options.os_target                           = .WASM;
        options.cpu_target                          = .CUSTOM;
        options.emit_debug_info                     = ifx is_release then .NONE else .DWARF;
        options.backtrace_on_crash                  = .OFF;
        options.output_executable_name              = "main";
        options.llvm_options.target_system_features = "+bulk-memory";
        options.llvm_options.enable_split_modules   = false;
        options.llvm_options.function_sections      = true;

        STACK_SIZE :: 24 * 1024;
        options.additional_linker_arguments = .[
            "--stack-first", "-z", tprint("stack-size=%", STACK_SIZE),
            tprint("%/modules/Ilo/modules/walloc.o", #filepath),
        ];
    } else {
        options.output_executable_name = "game";
        // We're forced to currently use the LLVM backend, because
        // raddbg only works with it for some reasons.
        options.backend                             = .LLVM;
    }

    for options.import_path  array_add(*import_paths, it);
    options.import_path = import_paths;
    set_build_options(options, w);

    if target_is_wasm  remap_import(w, "*", "Default_Allocator", "Walloc");

    plugins   : [..] *Metaprogram_Plugin;
    to_create : [..] Plugin_To_Create;
    if use_iprof {
        iprof := array_add(*to_create);
        iprof.name = "Iprof";
        array_add(*iprof.options, "-modules");
    }
    if !init_plugins(to_create, *plugins, w) {
        compiler_report("Cannot start the metaprogram plugins.");
        return;
    }

    if use_iprof {
        flags : Intercept_Flags;
        for plugins  if it.before_intercept  it.before_intercept(it, *flags);
        compiler_begin_intercept(w, flags);
        for plugins  if it.add_source  it.add_source(it);
    }

    add_build_string(tprint("DEBUG_BUILD :: %;", !is_release), w);
    add_build_file(tprint("%main.jai", #filepath), w);

    if use_iprof {
        while true {
            message := compiler_wait_for_message();
            for plugins  if it.message  it.message(it, message);
            if message.kind == .COMPLETE  break;
        }
        compiler_end_intercept(w);
        for plugins  if it.finish    it.finish(it);
        for plugins  if it.shutdown  it.shutdown(it);
    }

    if target_is_wasm {
        page_source_path := tprint("%modules/Ilo/backend/wasm", #filepath);
        for string.["index.html", "ilo.js"] {
            copy_file(tprint("%/%", page_source_path, it), tprint("%%", output_path, it));
        }
    }
}

#import "Basic";
#import "Compiler";
#import "File";
#import "File_Utilities";
#import "Metaprogram_Plugins";
#import,file "modules/Ilo/pack_build.jai";
