#module_parameters(DEBUG_BUILD := false);

Qoa :: #import,file "modules/Qoa.jai";
Qoi :: #import,file "modules/Qoi.jai";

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
