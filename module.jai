// PACK_PATH, if set, is where a native build reads data.pack from, and watches it for a new one while running.
// It is for development: the game points it at the pack the editor writes. Without it the pack is the
// data.pack next to the executable, which is still watched.
#module_parameters(DEBUG_BUILD := false, PACK_PATH := "");

Qoa :: #import,file "modules/Qoa.jai";
Qoi :: #import,file "modules/Qoi.jai";

#load "hash.jai";
#load "image.jai";
#load "draw.jai";
#load "buffers.jai";
#load "camera.jai";
#load "animation.jai";
#load "dbg.jai";
#load "shade.jai";
#load "backend/api.jai";
#load "world.jai";

#if OS == .WASM {
    #load "backend/wasm/index.jai";
} else {
    #load "backend/jailibs/index.jai";
}
